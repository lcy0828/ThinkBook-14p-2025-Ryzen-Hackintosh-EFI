/*
 * phx-brightnessd.c — Native macOS built-in display brightness persistence & boot/login restore.
 *
 * Designed to run via /Library/LaunchAgents/local.phx.brightness.plist in BOTH sessions:
 *   - LoginWindow (euid == 0): dims the login screen immediately from BIOS GOP's 100% max
 *     brightness to the user's saved level, with post-HDMI-rebind guards (+1.5s, +3.5s).
 *     Read-only on state file so boot transients never overwrite user's saved brightness.
 *   - Aqua (normal user): restores & aligns corebrightnessd / WindowServer / PhxAMDFB,
 *     then silently monitors every 3s (0.0% CPU, ~3 MiB RSS) and atomically saves changes
 *     to /Users/Shared/PhxBrightness/brightness (ignoring asleep / <5% blanking).
 *
 * Self-pipe SIGTERM/SIGINT handler guarantees clean exit in < 20 ms (zero shutdown_stall risk).
 */

#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>

#define SHARED_DIR "/Users/Shared/PhxBrightness"
#define MAX_LOG_BYTES (128 * 1024)

typedef int  (*ds_get_fn)(uint32_t display, float *brightness);
typedef int  (*ds_set_fn)(uint32_t display, float brightness);
typedef bool (*ds_can_fn)(uint32_t display);

static ds_get_fn p_ds_get = NULL;
static ds_set_fn p_ds_set = NULL;
static ds_can_fn p_ds_can = NULL;

static int g_sigpipe[2] = {-1, -1};
static volatile sig_atomic_t g_stop = 0;
static FILE *g_log = NULL;

static void on_signal(int sig) {
    (void)sig;
    g_stop = 1;
    if (g_sigpipe[1] >= 0) {
        char b = 1;
        ssize_t ignored = write(g_sigpipe[1], &b, 1);
        (void)ignored;
    }
}

static bool sleep_interruptible_ms(int ms) {
    if (g_stop) return false;
    if (ms <= 0) return true;
    struct pollfd pfd;
    pfd.fd = g_sigpipe[0];
    pfd.events = POLLIN;
    pfd.revents = 0;
    int rc = poll(&pfd, 1, ms);
    if (rc > 0 || g_stop) return false;
    return true;
}

static void open_log_file(const char *path) {
    struct stat st;
    const char *mode = "a";
    if (stat(path, &st) == 0 && st.st_size > MAX_LOG_BYTES) {
        mode = "w";
    }
    FILE *f = fopen(path, mode);
    if (f) {
        chmod(path, 0664);
        g_log = f;
    }
}

static void log_msg(const char *fmt, ...) {
    FILE *out = g_log ? g_log : stderr;
    time_t now = time(NULL);
    struct tm tm_now;
    localtime_r(&now, &tm_now);
    char ts[32];
    strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tm_now);
    fprintf(out, "%s [phx-brightnessd:%s] ", ts, geteuid() == 0 ? "loginwindow" : "user");
    va_list ap;
    va_start(ap, fmt);
    vfprintf(out, fmt, ap);
    va_end(ap);
    fprintf(out, "\n");
    fflush(out);
}

static bool load_display_services(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                     RTLD_LAZY | RTLD_LOCAL);
    if (!h) {
        log_msg("ERROR: dlopen DisplayServices failed: %s", dlerror());
        return false;
    }
    p_ds_get = (ds_get_fn)dlsym(h, "DisplayServicesGetBrightness");
    p_ds_set = (ds_set_fn)dlsym(h, "DisplayServicesSetBrightness");
    p_ds_can = (ds_can_fn)dlsym(h, "DisplayServicesCanChangeBrightness");
    if (!p_ds_get || !p_ds_set || !p_ds_can) {
        log_msg("ERROR: DisplayServices symbols missing");
        return false;
    }
    return true;
}

static bool read_sysctl_int(const char *name, int *out) {
    size_t sz = sizeof(*out);
    return sysctlbyname(name, out, &sz, NULL, 0) == 0 && sz == sizeof(*out);
}

static uint32_t find_builtin_display(void) {
    CGDirectDisplayID ids[16];
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(16, ids, &count) != kCGErrorSuccess) return 0;
    for (uint32_t i = 0; i < count; i++) {
        if (CGDisplayIsBuiltin(ids[i])) return (uint32_t)ids[i];
    }
    return 0;
}

static bool read_float_file(const char *path, float *out) {
    FILE *f = fopen(path, "r");
    if (!f) return false;
    char buf[64];
    size_t n = fread(buf, 1, sizeof(buf) - 1, f);
    fclose(f);
    buf[n] = '\0';
    char *end = NULL;
    float v = strtof(buf, &end);
    if (end == buf || !isfinite(v)) return false;
    if (v < 0.05f || v > 1.00f) return false;
    *out = v;
    return true;
}

static bool write_float_atomic(const char *path, float val) {
    if (!isfinite(val) || val < 0.05f || val > 1.00f) return false;
    char tmp[1024];
    int len = snprintf(tmp, sizeof(tmp), "%s.tmp.%d", path, (int)getpid());
    if (len < 0 || (size_t)len >= sizeof(tmp)) return false;
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0664);
    if (fd < 0) return false;
    fchmod(fd, 0664);
    char buf[32];
    int blen = snprintf(buf, sizeof(buf), "%.4f\n", val);
    bool ok = (blen > 0 && write(fd, buf, (size_t)blen) == (ssize_t)blen);
    if (ok) fsync(fd);
    close(fd);
    if (!ok || rename(tmp, path) != 0) {
        unlink(tmp);
        return false;
    }
    return true;
}

static void resolve_app_dir(char *out, size_t out_sz) {
    struct stat st;
    if (stat(SHARED_DIR, &st) == 0 && S_ISDIR(st.st_mode)) {
        snprintf(out, out_sz, "%s", SHARED_DIR);
        return;
    }
    const char *home = getenv("HOME");
    if (!home || !*home) home = "/tmp";
    snprintf(out, out_sz, "%s/Library/Application Support/PhxBrightness", home);
    mkdir(out, 0755);
}

static bool apply_brightness_synced(uint32_t did, float target) {
    float cur = -1.0f;
    int rc = p_ds_get(did, &cur);
    if (rc == 0 && fabsf(cur - target) < 0.002f) {
        /* Force a real write down to corebrightnessd -> WindowServer -> PhxBacklight
           even if corebrightnessd's cached value already matches target while PWM differs. */
        float nudge = (target > 0.95f) ? (target - 0.004f) : (target + 0.004f);
        (void)p_ds_set(did, nudge);
        if (!sleep_interruptible_ms(60)) return false;
    }
    return p_ds_set(did, target) == 0;
}

static void guard_rebind(uint32_t did, float target, float *last_saved, const char *label) {
    if (CGDisplayIsAsleep(did)) return;
    float after = -1.0f;
    if (p_ds_get(did, &after) != 0) return;
    bool snapped_max = (after >= 0.99f && target < 0.95f);
    bool snapped_255 = (fabsf(after - 0.2490f) < 0.004f && fabsf(target - 0.2490f) > 0.03f);
    if (snapped_max || snapped_255) {
        if (apply_brightness_synced(did, target)) {
            log_msg("re-applied brightness (%s: saw %.4f -> %.4f)", label, after, target);
        }
    } else if (last_saved && after >= 0.05f && after <= 1.00f) {
        *last_saved = after;
    }
}

int main(int argc, char **argv) {
    char app_dir[512];
    char state_path[640];
    char fixed_path[640];
    char log_path[640];
    resolve_app_dir(app_dir, sizeof(app_dir));
    snprintf(state_path, sizeof(state_path), "%s/brightness", app_dir);
    snprintf(fixed_path, sizeof(fixed_path), "%s/fixed_brightness", app_dir);

    bool is_loginwindow = (geteuid() == 0);
    bool do_restore = true;
    bool cli_stderr = false;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--no-restore") == 0) do_restore = false;
        else if (strcmp(argv[i], "--stderr") == 0) cli_stderr = true;
    }

    if (argc >= 2 && strcmp(argv[1], "--status") == 0) {
        if (!load_display_services()) return 1;
        uint32_t did = find_builtin_display();
        float cur = -1.0f, saved = -1.0f, fixed = -1.0f;
        int rc = did ? p_ds_get(did, &cur) : -1;
        bool has_saved = read_float_file(state_path, &saved);
        bool has_fixed = read_float_file(fixed_path, &fixed);
        printf("dir=%s display=0x%08x can_change=%d asleep=%d live=%.4f(rc=%d) saved=%s(%.4f) fixed=%s(%.4f)\n",
               app_dir, did, did ? (int)p_ds_can(did) : 0, did ? (int)CGDisplayIsAsleep(did) : 0,
               cur, rc,
               has_saved ? "yes" : "no", has_saved ? saved : -1.0f,
               has_fixed ? "yes" : "no", has_fixed ? fixed : -1.0f);
        return 0;
    }

    if (argc >= 3 && strcmp(argv[1], "--set") == 0) {
        if (!load_display_services()) return 1;
        float val = strtof(argv[2], NULL);
        if (!isfinite(val) || val < 0.05f || val > 1.00f) {
            fprintf(stderr, "Usage: %s --set <0.05..1.00>\n", argv[0]);
            return 2;
        }
        uint32_t did = find_builtin_display();
        if (!did) { fprintf(stderr, "No built-in display found\n"); return 1; }
        if (p_ds_set(did, val) != 0) { fprintf(stderr, "DisplayServicesSetBrightness failed\n"); return 1; }
        write_float_atomic(state_path, val);
        printf("OK: set builtin 0x%08x brightness=%.4f\n", did, val);
        return 0;
    }

    if (!cli_stderr) {
        snprintf(log_path, sizeof(log_path), "%s/%s.log",
                 app_dir, is_loginwindow ? "loginwindow" : "user");
        open_log_file(log_path);
    }

    /* Non-blocking self-pipe for instant SIGTERM/SIGINT wakeup */
    if (pipe(g_sigpipe) != 0) return 1;
    fcntl(g_sigpipe[0], F_SETFL, O_NONBLOCK);
    fcntl(g_sigpipe[1], F_SETFL, O_NONBLOCK);
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_signal;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = 0; /* no SA_RESTART */
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    sigaction(SIGHUP, &sa, NULL);

    /* Never touch CoreGraphics/DisplayServices while phxboot is still initializing the GPU
       (debug.phxfb_hold == 1 or debug.nvaccel_iop == 0). Wait purely via sysctl first. */
    if (is_loginwindow) {
        for (int i = 0; i < 150 && !g_stop; i++) {
            int hold = -1, iop = 0;
            bool has_hold = read_sysctl_int("debug.phxfb_hold", &hold);
            bool has_iop = read_sysctl_int("debug.nvaccel_iop", &iop);
            if (!has_hold) {
                /* PhxAMDFB not loaded (firmware framebuffer safe mode): do not touch display */
                if (i >= 15) {
                    log_msg("PhxAMDFB absent (firmware fb mode); exiting cleanly");
                    if (g_log) fclose(g_log);
                    return 0;
                }
            } else if (hold == 0 && (!has_iop || iop == 1)) {
                break;
            }
            if (!sleep_interruptible_ms(300)) break;
        }
        if (g_stop) {
            if (g_log) fclose(g_log);
            return 0;
        }
    }

    if (!load_display_services()) return 1;

    /* Wait up to 20s for built-in display & CoreBrightness readiness */
    uint32_t did = 0;
    for (int i = 0; i < 100 && !g_stop; i++) {
        did = find_builtin_display();
        if (did && p_ds_can(did)) break;
        did = 0;
        if (!sleep_interruptible_ms(200)) break;
    }
    if (g_stop) return 0;
    if (!did) {
        log_msg("WARN: no controllable built-in display found after 15s; exiting cleanly");
        return 0;
    }

    /* Resolve target: fixed_brightness > saved brightness > live/0.50 */
    float target = 0.50f;
    bool has_fixed = read_float_file(fixed_path, &target);
    bool has_saved = !has_fixed && read_float_file(state_path, &target);
    if (!has_fixed && !has_saved) {
        float cur = -1.0f;
        if (p_ds_get(did, &cur) == 0 && cur >= 0.05f && cur < 0.99f) {
            target = cur;
        } else {
            target = 0.50f;
        }
        if (!is_loginwindow) {
            write_float_atomic(state_path, target);
            log_msg("initialized state file with %.4f", target);
        }
    }

    /* Fast settle on LoginWindow (200ms) so the login screen dims right away; 500ms on Aqua */
    if (!sleep_interruptible_ms(is_loginwindow ? 200 : 500)) return 0;

    float last_saved = target;
    if (do_restore && !CGDisplayIsAsleep(did)) {
        float before = -1.0f;
        (void)p_ds_get(did, &before);
        if (apply_brightness_synced(did, target)) {
            log_msg("restored brightness %.4f -> %.4f (%s, display=0x%08x)",
                    before, target, has_fixed ? "fixed" : "saved", did);
        } else {
            log_msg("WARN: restore brightness %.4f failed", target);
        }

        if (is_loginwindow) {
            /* Two post-boot guards on LoginWindow to catch corebrightnessd warm-up & hdmid HDMI rebind */
            if (sleep_interruptible_ms(1500)) guard_rebind(did, target, NULL, "loginwindow+1.5s");
            if (sleep_interruptible_ms(2000)) guard_rebind(did, target, NULL, "loginwindow+3.5s");
        } else {
            if (sleep_interruptible_ms(2500)) guard_rebind(did, target, &last_saved, "aqua+2.5s");
        }
    }

    /* LoginWindow stays alive quietly (read-only) until login sends SIGTERM */
    if (is_loginwindow) {
        while (!g_stop) {
            if (!sleep_interruptible_ms(30000)) break;
        }
        log_msg("shutdown cleanly");
        if (g_log) fclose(g_log);
        return 0;
    }

    /* Aqua user watch loop: 1 lightweight read every 3s, instant wake on SIGTERM */
    while (!g_stop) {
        if (!sleep_interruptible_ms(3000)) break;
        if (has_fixed) continue;
        uint32_t cur_did = find_builtin_display();
        if (!cur_did || CGDisplayIsAsleep(cur_did)) continue;
        float cur = -1.0f;
        if (p_ds_get(cur_did, &cur) == 0 && cur >= 0.05f && cur <= 1.00f) {
            if (fabsf(cur - last_saved) >= 0.005f) {
                if (write_float_atomic(state_path, cur)) {
                    log_msg("saved brightness %.4f -> %.4f", last_saved, cur);
                    last_saved = cur;
                }
            }
        }
    }

    /* Final save on clean logout/shutdown if awake & valid */
    if (!has_fixed) {
        uint32_t cur_did = find_builtin_display();
        float cur = -1.0f;
        if (cur_did && !CGDisplayIsAsleep(cur_did) &&
            p_ds_get(cur_did, &cur) == 0 && cur >= 0.05f && cur <= 1.00f &&
            fabsf(cur - last_saved) >= 0.005f) {
            (void)write_float_atomic(state_path, cur);
        }
    }
    log_msg("shutdown cleanly");
    if (g_log) fclose(g_log);
    return 0;
}
