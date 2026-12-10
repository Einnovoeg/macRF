#ifndef CSOAPYBRIDGE_H
#define CSOAPYBRIDGE_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Returns 1 when libSoapySDR can be loaded.
int wl_soapy_available(void);

/// JSON array of discovered devices. Caller frees with wl_free().
char *wl_soapy_enumerate_json(void);

void wl_free(void *pointer);

/// Opens a device from a SoapySDR argument string ("driver=hackrf,serial=…").
void *wl_soapy_open(const char *args);
void wl_soapy_close(void *device);

/// Fills observed capabilities. Frequency ranges are written as (lower, upper)
/// pairs so disjoint ranges stay disjoint; anything the driver does not report
/// is left zero. Returns 1 on success.
int wl_soapy_capabilities(void *device,
                          double *rx_pairs, int rx_capacity, int *rx_count,
                          double *tx_pairs, int tx_capacity, int *tx_count,
                          double *min_rate, double *max_rate,
                          int *full_duplex,
                          char *antenna, size_t antenna_length);

/// Observed RX gain range in dB. Returns 1 on success.
int wl_soapy_gain_range(void *device, double *min_gain, double *max_gain);

/// Retunes an active RX stream without closing and re-opening it.
int wl_soapy_set_frequency(void *device, double frequency);
int wl_soapy_set_gain(void *device, double gain);
int wl_soapy_set_sample_rate(void *device, double rate);

int wl_soapy_rx_start(void *device, double rate, double frequency, double gain);
/// Reads interleaved CF32 samples. Returns frames read, 0 when the read timed
/// out or overflowed (stream is still healthy), or -2 on a stream error.
int wl_soapy_rx_read(void *device, float *buffer, size_t frames);
int wl_soapy_rx_stop(void *device);

int wl_soapy_tx_start(void *device, double rate, double frequency, double gain);
int wl_soapy_tx_write(void *device, const float *buffer, size_t frames);
int wl_soapy_tx_stop(void *device);

const char *wl_soapy_error(void);

#ifdef __cplusplus
}
#endif

#endif
