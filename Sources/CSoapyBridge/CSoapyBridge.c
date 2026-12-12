#include "include/CSoapyBridge.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* Minimal SoapySDR ABI, resolved at runtime so the app builds and runs
   without SoapySDR installed. Values match SoapySDR/Constants.h exactly:
   TX is 0 and RX is 1. Getting these backwards makes every RX call open a TX
   direction, which RX-only radios reject. */
#define SOAPY_SDR_TX 0
#define SOAPY_SDR_RX 1

/* Stream results from SoapySDR/Errors.h. Anything below -1 other than an
   overflow means the stream is no longer usable. */
#define SOAPY_SDR_TIMEOUT (-1)
#define SOAPY_SDR_STREAM_ERROR (-2)
#define SOAPY_SDR_CORRUPTION (-3)
#define SOAPY_SDR_OVERFLOW (-4)

/* Field order must match SoapySDR/Types.h exactly: size first, then keys and
   vals. Reading a mis-ordered struct only crashes once a device is present. */
typedef struct {
    size_t size;
    char **keys;
    char **vals;
} SoapySDRKwargs;

typedef struct {
    double minimum;
    double maximum;
    double step;
} SoapySDRRange;

typedef struct SoapySDRDevice SoapySDRDevice;
typedef struct SoapySDRStream SoapySDRStream;

typedef SoapySDRKwargs *(*fn_enumerate)(const SoapySDRKwargs *, size_t *);
typedef void (*fn_kwargs_clear)(SoapySDRKwargs *, size_t);
typedef SoapySDRDevice *(*fn_make)(const SoapySDRKwargs *);
typedef void (*fn_unmake)(SoapySDRDevice *);
typedef const char *(*fn_str1)(const SoapySDRDevice *);
typedef size_t (*fn_num_channels)(const SoapySDRDevice *, int);
typedef int (*fn_set_double)(SoapySDRDevice *, int, size_t, double);
typedef int (*fn_set_freq)(SoapySDRDevice *, int, size_t, double, const SoapySDRKwargs *);
typedef SoapySDRRange *(*fn_ranges)(SoapySDRDevice *, int, size_t, size_t *);
/* SoapySDR 0.9 returns a single gain range by value; only the frequency and
   sample-rate getters return counted arrays. */
typedef SoapySDRRange (*fn_gain_range)(const SoapySDRDevice *, int, size_t);
typedef int (*fn_full_duplex)(const SoapySDRDevice *, int, size_t);
typedef SoapySDRStream *(*fn_setup)(SoapySDRDevice *, int, const char *, const size_t *, size_t, const SoapySDRKwargs *);
typedef int (*fn_activate)(SoapySDRDevice *, SoapySDRStream *, int, long long, size_t);
typedef int (*fn_close_stream)(SoapySDRDevice *, SoapySDRStream *);
typedef int (*fn_read)(SoapySDRDevice *, SoapySDRStream *, void *const *, size_t, int *, long long *, long);
typedef int (*fn_write)(SoapySDRDevice *, SoapySDRStream *, const void *const *, size_t, int *, long long *, long);
typedef const char *(*fn_last_error)(void);
typedef const char *(*fn_antenna)(const SoapySDRDevice *, int, size_t);
typedef void (*fn_free)(void *);

static void *g_lib = NULL;
static int g_tried = 0;
static char g_error[512];

static fn_enumerate p_enumerate;
static fn_kwargs_clear p_kwargs_clear;
static fn_make p_make;
static fn_unmake p_unmake;
static fn_str1 p_driver_key;
static fn_str1 p_hardware_key;
static fn_num_channels p_num_channels;
static fn_set_double p_set_rate;
static fn_set_double p_set_gain;
static fn_set_freq p_set_freq;
static fn_ranges p_freq_ranges;
static fn_ranges p_rate_ranges;
static fn_gain_range p_gain_range;
static fn_full_duplex p_full_duplex;
static fn_setup p_setup;
static fn_activate p_activate;
static fn_close_stream p_close_stream;
static fn_read p_read;
static fn_write p_write;
static fn_last_error p_last_error;
static fn_antenna p_antenna;
static fn_free p_soapy_free;

typedef struct {
    SoapySDRDevice *device;
    SoapySDRStream *rx;
    SoapySDRStream *tx;
} WLDevice;

static void set_error(const char *message) {
    if (!message) message = "unknown SoapySDR error";
    snprintf(g_error, sizeof(g_error), "%s", message);
}

/* SoapySDR allocates the range arrays it hands out; they must go back through
   SoapySDR_free rather than free(), which is not a valid pairing on libc++. */
static void ranges_free(SoapySDRRange *ranges) {
    if (!ranges) return;
    if (p_soapy_free) p_soapy_free(ranges);
    else free(ranges);
}

/* macRF keeps its own copy of the SoapySDR runtime under Application Support
   (scripts/bundle-soapy-runtime.sh). Loading that first keeps the app off the
   Homebrew volume, which macOS protects with a per-signature permission prompt:
   every rebuild would ask again. MACRF_SOAPY_RUNTIME overrides the folder for
   tests and for a runtime kept somewhere else. */
static char g_runtime[1024];
static char g_local_lib[1200];
static char g_local_modules[1200];

static void resolve_local_runtime(void) {
    g_runtime[0] = g_local_lib[0] = g_local_modules[0] = 0;
    const char *override = getenv("MACRF_SOAPY_RUNTIME");
    if (override && override[0]) {
        snprintf(g_runtime, sizeof g_runtime, "%s", override);
    } else {
        const char *home = getenv("HOME");
        if (!home || !home[0]) return;
        snprintf(g_runtime, sizeof g_runtime,
                 "%s/Library/Application Support/dev.macrf.receiver/soapy", home);
    }
    snprintf(g_local_lib, sizeof g_local_lib, "%s/lib/libSoapySDR.dylib", g_runtime);
    snprintf(g_local_modules, sizeof g_local_modules,
             "%s/lib/SoapySDR/modules0.9", g_runtime);
}

static int load_soapy(void) {
    if (g_tried) return g_lib != NULL;
    g_tried = 1;
    resolve_local_runtime();
    /* SoapySDR looks for device modules under its root path. Pointing the root
       at the private copy keeps it from also scanning the Homebrew volume,
       which would load the same module twice and make enumeration empty. */
    if (g_runtime[0] && access(g_runtime, R_OK) == 0) {
        setenv("SOAPY_SDR_ROOT", g_runtime, 1);
    } else {
        unsetenv("SOAPY_SDR_ROOT");
    }
    const char *candidates[] = {
        g_local_lib,
        "libSoapySDR.dylib",
        "/opt/homebrew/lib/libSoapySDR.dylib",
        "/usr/local/lib/libSoapySDR.dylib",
        "libSoapySDR.so.0.8",
        "libSoapySDR.so"
    };
    for (size_t i = 0; i < sizeof(candidates) / sizeof(candidates[0]) && !g_lib; i++) {
        // RTLD_GLOBAL is required, not cosmetic: SoapySDR's device modules
        // (libHackRFSupport.so and friends) are built with a flat namespace and
        // resolve SoapySDR symbols through the process-wide symbol table. With
        // RTLD_LOCAL those modules fail to load and enumeration silently comes
        // back empty, which looks exactly like "no hardware attached".
        g_lib = dlopen(candidates[i], RTLD_NOW | RTLD_GLOBAL);
    }
    if (!g_lib) {
        set_error(dlerror());
        return 0;
    }
#define RESOLVE(var, name) do { *(void **)(&var) = dlsym(g_lib, name); } while (0)
    RESOLVE(p_enumerate, "SoapySDRDevice_enumerate");
    RESOLVE(p_kwargs_clear, "SoapySDRKwargsList_clear");
    RESOLVE(p_make, "SoapySDRDevice_make");
    RESOLVE(p_unmake, "SoapySDRDevice_unmake");
    RESOLVE(p_driver_key, "SoapySDRDevice_getDriverKey");
    RESOLVE(p_hardware_key, "SoapySDRDevice_getHardwareKey");
    RESOLVE(p_num_channels, "SoapySDRDevice_getNumChannels");
    RESOLVE(p_set_rate, "SoapySDRDevice_setSampleRate");
    RESOLVE(p_set_gain, "SoapySDRDevice_setGain");
    RESOLVE(p_set_freq, "SoapySDRDevice_setFrequency");
    RESOLVE(p_freq_ranges, "SoapySDRDevice_getFrequencyRange");
    RESOLVE(p_rate_ranges, "SoapySDRDevice_getSampleRateRange");
    RESOLVE(p_gain_range, "SoapySDRDevice_getGainRange");
    RESOLVE(p_full_duplex, "SoapySDRDevice_getFullDuplex");
    RESOLVE(p_setup, "SoapySDRDevice_setupStream");
    RESOLVE(p_activate, "SoapySDRDevice_activateStream");
    RESOLVE(p_close_stream, "SoapySDRDevice_closeStream");
    RESOLVE(p_read, "SoapySDRDevice_readStream");
    RESOLVE(p_write, "SoapySDRDevice_writeStream");
    RESOLVE(p_last_error, "SoapySDRDevice_lastError");
    RESOLVE(p_antenna, "SoapySDRDevice_getAntenna");
    RESOLVE(p_soapy_free, "SoapySDR_free");
#undef RESOLVE

    if (!p_enumerate || !p_make || !p_setup || !p_read) {
        set_error("SoapySDR is present but its ABI could not be resolved");
        dlclose(g_lib);
        g_lib = NULL;
        return 0;
    }
    return 1;
}

int wl_soapy_available(void) {
    return load_soapy();
}

void wl_free(void *pointer) {
    free(pointer);
}

const char *wl_soapy_error(void) {
    if (p_last_error && g_lib) {
        const char *last = p_last_error();
        if (last && *last) return last;
    }
    return g_error[0] ? g_error : "no SoapySDR device";
}

/* ---- small string builder ------------------------------------------------ */

typedef struct {
    char *data;
    size_t length;
    size_t capacity;
} Buffer;

static int buffer_reserve(Buffer *b, size_t extra) {
    if (b->length + extra + 1 <= b->capacity) return 1;
    size_t capacity = b->capacity ? b->capacity : 512;
    while (capacity < b->length + extra + 1) capacity *= 2;
    char *grown = (char *)realloc(b->data, capacity);
    if (!grown) return 0;
    b->data = grown;
    b->capacity = capacity;
    return 1;
}

static void buffer_append(Buffer *b, const char *text) {
    if (!text) return;
    size_t len = strlen(text);
    if (!buffer_reserve(b, len)) return;
    memcpy(b->data + b->length, text, len);
    b->length += len;
    b->data[b->length] = '\0';
}

static void buffer_append_json(Buffer *b, const char *text) {
    if (!text) return;
    for (const char *p = text; *p; p++) {
        char escaped[8];
        switch (*p) {
        case '"': buffer_append(b, "\\\""); break;
        case '\\': buffer_append(b, "\\\\"); break;
        case '\n': buffer_append(b, "\\n"); break;
        case '\r': buffer_append(b, "\\r"); break;
        case '\t': buffer_append(b, "\\t"); break;
        default:
            if ((unsigned char)*p < 0x20) {
                snprintf(escaped, sizeof(escaped), "\\u%04x", (unsigned char)*p);
                buffer_append(b, escaped);
            } else {
                char one[2] = { *p, 0 };
                buffer_append(b, one);
            }
        }
    }
}

/* ---- kwargs -------------------------------------------------------------- */

static SoapySDRKwargs kwargs_parse(const char *args) {
    SoapySDRKwargs out = { 0, NULL, NULL };
    if (!args || !*args) return out;
    char *copy = strdup(args);
    if (!copy) return out;
    char *save = NULL;
    char *token = strtok_r(copy, ",", &save);
    while (token) {
        while (*token == ' ') token++;
        char *equals = strchr(token, '=');
        if (equals) {
            *equals = '\0';
            const char *key = token;
            const char *value = equals + 1;
            char **keys = (char **)realloc(out.keys, sizeof(char *) * (out.size + 1));
            char **vals = (char **)realloc(out.vals, sizeof(char *) * (out.size + 1));
            if (!keys || !vals) { free(keys); free(vals); break; }
            out.keys = keys;
            out.vals = vals;
            out.keys[out.size] = strdup(key);
            out.vals[out.size] = strdup(value);
            out.size++;
        }
        token = strtok_r(NULL, ",", &save);
    }
    free(copy);
    return out;
}

static void kwargs_free(SoapySDRKwargs *kwargs) {
    if (!kwargs) return;
    for (size_t i = 0; i < kwargs->size; i++) {
        free(kwargs->keys[i]);
        free(kwargs->vals[i]);
    }
    free(kwargs->keys);
    free(kwargs->vals);
    kwargs->keys = NULL;
    kwargs->vals = NULL;
    kwargs->size = 0;
}

/* ---- enumeration --------------------------------------------------------- */

char *wl_soapy_enumerate_json(void) {
    if (!load_soapy()) return NULL;
    size_t count = 0;
    SoapySDRKwargs *list = p_enumerate(NULL, &count);
    if (!list) {
        set_error(wl_soapy_error());
        return NULL;
    }

    Buffer out;
    memset(&out, 0, sizeof(out));
    buffer_append(&out, "[");

    for (size_t i = 0; i < count; i++) {
        SoapySDRKwargs entry = list[i];
        const char *driver = NULL;
        const char *label = NULL;
        const char *serial = NULL;
        Buffer args;
        memset(&args, 0, sizeof(args));

        for (size_t k = 0; k < entry.size; k++) {
            const char *key = entry.keys[k];
            const char *value = entry.vals[k];
            if (strcmp(key, "driver") == 0) driver = value;
            else if (strcmp(key, "label") == 0) label = value;
            else if (strcmp(key, "serial") == 0) serial = value;

            if (args.length) buffer_append(&args, ",");
            buffer_append(&args, key);
            buffer_append(&args, "=");
            buffer_append(&args, value);
        }

        if (i) buffer_append(&out, ",");
        buffer_append(&out, "{\"driver\":\"");
        buffer_append_json(&out, driver ? driver : "unknown");
        buffer_append(&out, "\",\"label\":\"");
        buffer_append_json(&out, label ? label : (driver ? driver : "SDR"));
        buffer_append(&out, "\",\"serial\":\"");
        buffer_append_json(&out, serial ? serial : "");
        buffer_append(&out, "\",\"args\":\"");
        buffer_append_json(&out, args.data ? args.data : "");
        buffer_append(&out, "\"}");
        free(args.data);
    }

    buffer_append(&out, "]");
    if (p_kwargs_clear) p_kwargs_clear(list, count);
    return out.data;
}

/* ---- device lifecycle ---------------------------------------------------- */

void *wl_soapy_open(const char *args) {
    if (!load_soapy()) return NULL;
    SoapySDRKwargs kwargs = kwargs_parse(args);
    SoapySDRDevice *device = p_make(&kwargs);
    kwargs_free(&kwargs);
    if (!device) {
        set_error(wl_soapy_error());
        return NULL;
    }
    WLDevice *handle = (WLDevice *)calloc(1, sizeof(WLDevice));
    if (!handle) {
        p_unmake(device);
        set_error("out of memory");
        return NULL;
    }
    handle->device = device;
    return handle;
}

void wl_soapy_close(void *pointer) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle) return;
    if (handle->rx) {
        p_activate(handle->device, handle->rx, 0, 0, 0);
        p_close_stream(handle->device, handle->rx);
    }
    if (handle->tx) {
        p_activate(handle->device, handle->tx, 0, 0, 0);
        p_close_stream(handle->device, handle->tx);
    }
    if (handle->device) p_unmake(handle->device);
    free(handle);
}

/* Copies each published range as a (lower, upper) pair. Ranges are never
 * min/max'd together: an Airspy HF+ publishes 0.5–31 MHz and 60–260 MHz, and
 * collapsing them would claim coverage of the 31–60 MHz gap it cannot hear. */
static int copy_ranges(SoapySDRRange *ranges, size_t count,
                       double *pairs, int capacity, int *out_count) {
    int written = 0;
    if (pairs && capacity > 0) {
        for (size_t i = 0; i < count && written < capacity; i++) {
            if (!(ranges[i].maximum > ranges[i].minimum)) continue;
            pairs[written * 2] = ranges[i].minimum;
            pairs[written * 2 + 1] = ranges[i].maximum;
            written++;
        }
    }
    if (out_count) *out_count = written;
    return written;
}

int wl_soapy_capabilities(void *pointer,
                          double *rx_pairs, int rx_capacity, int *rx_count,
                          double *tx_pairs, int tx_capacity, int *tx_count,
                          double *min_rate, double *max_rate,
                          int *full_duplex,
                          char *antenna, size_t antenna_length) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->device) return 0;
    SoapySDRDevice *device = handle->device;

    if (rx_count) *rx_count = 0;
    if (rx_pairs) {
        size_t count = 0;
        SoapySDRRange *ranges = p_freq_ranges(device, SOAPY_SDR_RX, 0, &count);
        if (ranges) {
            copy_ranges(ranges, count, rx_pairs, rx_capacity, rx_count);
            ranges_free(ranges);
        }
    }

    if (tx_count) *tx_count = 0;
    if (tx_pairs && p_num_channels(device, SOAPY_SDR_TX) > 0) {
        size_t count = 0;
        SoapySDRRange *ranges = p_freq_ranges(device, SOAPY_SDR_TX, 0, &count);
        if (ranges) {
            copy_ranges(ranges, count, tx_pairs, tx_capacity, tx_count);
            ranges_free(ranges);
        }
    }

    if (min_rate && max_rate) {
        size_t count = 0;
        SoapySDRRange *ranges = p_rate_ranges(device, SOAPY_SDR_RX, 0, &count);
        if (ranges && count > 0) {
            *min_rate = ranges[0].minimum;
            *max_rate = ranges[0].maximum;
            for (size_t i = 1; i < count; i++) {
                if (ranges[i].minimum < *min_rate) *min_rate = ranges[i].minimum;
                if (ranges[i].maximum > *max_rate) *max_rate = ranges[i].maximum;
            }
            ranges_free(ranges);
        }
    }

    if (full_duplex) {
        /* -1 means the driver did not report it; the catalogue value is kept. */
        *full_duplex = p_full_duplex ? p_full_duplex(device, SOAPY_SDR_RX, 0) : -1;
    }

    if (antenna && antenna_length > 0 && p_antenna) {
        const char *name = p_antenna(device, SOAPY_SDR_RX, 0);
        if (name) {
            snprintf(antenna, antenna_length, "%s", name);
        }
    }
    return 1;
}

/* ---- receive ------------------------------------------------------------- */

int wl_soapy_set_frequency(void *pointer, double frequency) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->device) return 0;
    if (p_set_freq(handle->device, SOAPY_SDR_RX, 0, frequency, NULL) != 0) {
        set_error(wl_soapy_error());
        return 0;
    }
    return 1;
}

int wl_soapy_set_gain(void *pointer, double gain) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->device || !p_set_gain) return 0;
    if (p_set_gain(handle->device, SOAPY_SDR_RX, 0, gain) != 0) {
        set_error(wl_soapy_error());
        return 0;
    }
    return 1;
}

int wl_soapy_set_sample_rate(void *pointer, double rate) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->device) return 0;
    if (p_set_rate(handle->device, SOAPY_SDR_RX, 0, rate) != 0) {
        set_error(wl_soapy_error());
        return 0;
    }
    return 1;
}

int wl_soapy_rx_start(void *pointer, double rate, double frequency, double gain) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->device) return 0;
    SoapySDRDevice *device = handle->device;

    if (handle->rx) {
        p_activate(device, handle->rx, 0, 0, 0);
        p_close_stream(device, handle->rx);
        handle->rx = NULL;
    }

    if (p_set_rate(device, SOAPY_SDR_RX, 0, rate) != 0) {
        set_error(wl_soapy_error());
        return 0;
    }
    if (p_set_freq(device, SOAPY_SDR_RX, 0, frequency, NULL) != 0) {
        set_error(wl_soapy_error());
        return 0;
    }
    p_set_gain(device, SOAPY_SDR_RX, 0, gain);

    size_t channel = 0;
    handle->rx = p_setup(device, SOAPY_SDR_RX, "CF32", &channel, 1, NULL);
    if (!handle->rx) {
        set_error(wl_soapy_error());
        return 0;
    }
    if (p_activate(device, handle->rx, 0, 0, 0) != 0) {
        set_error(wl_soapy_error());
        p_close_stream(device, handle->rx);
        handle->rx = NULL;
        return 0;
    }
    return 1;
}

int wl_soapy_rx_read(void *pointer, float *buffer, size_t frames) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->rx || !buffer) return -1;
    int flags = 0;
    long long time_ns = 0;
    void *buffs[1] = { buffer };
    int result = p_read(handle->device, handle->rx, buffs, frames, &flags, &time_ns, 100000);
    if (result >= 0) return result;

    /* A read that returns no samples is normal: the buffer was not ready yet,
       or the host could not keep up and the driver dropped a packet. Neither
       means the stream is broken, so report "no data" and keep streaming.
       Only a genuine stream error ends the stream. */
    switch (result) {
    case SOAPY_SDR_TIMEOUT:
    case SOAPY_SDR_OVERFLOW:
    case SOAPY_SDR_CORRUPTION:
        return 0;
    default:
        set_error(wl_soapy_error());
        return SOAPY_SDR_STREAM_ERROR;
    }
}

int wl_soapy_gain_range(void *pointer, double *min_gain, double *max_gain) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->device || !p_gain_range || !min_gain || !max_gain) return 0;
    SoapySDRRange range = p_gain_range(handle->device, SOAPY_SDR_RX, 0);
    if (range.maximum <= range.minimum) return 0;
    *min_gain = range.minimum;
    *max_gain = range.maximum;
    return 1;
}

int wl_soapy_rx_stop(void *pointer) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->rx) return 0;
    p_activate(handle->device, handle->rx, 0, 0, 0);
    p_close_stream(handle->device, handle->rx);
    handle->rx = NULL;
    return 1;
}

/* ---- transmit ------------------------------------------------------------ */

int wl_soapy_tx_start(void *pointer, double rate, double frequency, double gain) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->device) return 0;
    SoapySDRDevice *device = handle->device;
    if (p_num_channels(device, SOAPY_SDR_TX) < 1) {
        set_error("this radio has no transmit channel");
        return 0;
    }
    if (p_set_rate(device, SOAPY_SDR_TX, 0, rate) != 0) {
        set_error(wl_soapy_error());
        return 0;
    }
    if (p_set_freq(device, SOAPY_SDR_TX, 0, frequency, NULL) != 0) {
        set_error(wl_soapy_error());
        return 0;
    }
    p_set_gain(device, SOAPY_SDR_TX, 0, gain);

    size_t channel = 0;
    handle->tx = p_setup(device, SOAPY_SDR_TX, "CF32", &channel, 1, NULL);
    if (!handle->tx) {
        set_error(wl_soapy_error());
        return 0;
    }
    if (p_activate(device, handle->tx, 0, 0, 0) != 0) {
        set_error(wl_soapy_error());
        p_close_stream(device, handle->tx);
        handle->tx = NULL;
        return 0;
    }
    return 1;
}

int wl_soapy_tx_write(void *pointer, const float *buffer, size_t frames) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->tx || !buffer) return -1;
    size_t written = 0;
    while (written < frames) {
        int flags = 0;
        long long time_ns = 0;
        const void *buffs[1] = { buffer + written * 2 };
        int result = p_write(handle->device, handle->tx, buffs, frames - written,
                             &flags, &time_ns, 200000);
        if (result < 0) {
            set_error(wl_soapy_error());
            return -1;
        }
        if (result == 0) break;
        written += (size_t)result;
    }
    return (int)written;
}

int wl_soapy_tx_stop(void *pointer) {
    WLDevice *handle = (WLDevice *)pointer;
    if (!handle || !handle->tx) return 0;
    p_activate(handle->device, handle->tx, 0, 0, 0);
    p_close_stream(handle->device, handle->tx);
    handle->tx = NULL;
    return 1;
}
