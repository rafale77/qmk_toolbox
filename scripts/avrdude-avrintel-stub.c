/*
 * avrdude-avrintel-stub.c — replacement for avrdude's auto-generated
 * avrintel.c (several MB of source and compiled read-only data).
 *
 * The generated file carries the AVRINTEL/urclock part database
 * (uP_table plus per-part config/register/ISR tables). QMK Toolbox never
 * touches that database: it only programs via usbasp, usbtiny, avr109 and
 * avrisp, and its pruned avrdude.conf defines no urclock/AVRINTEL
 * programmer. nm across every object file confirms the only symbols the
 * rest of avrdude references are the five below (verified on v8.3; the
 * v7.3 set was identical).
 *
 * scripts/build-flashutils-arm64.sh (target: avrdude) copies this file over
 * src/avrintel.c and patches src/libavrdude-avrintel.h to shrink uP_table
 * from 431 entries to 1 before building.
 *
 * Safety of the single dummy entry:
 *   - config.c cfg_update_mcuid() loops over the table calling
 *     str_caseeq(desc, name) — a bare strcasecmp, so every entry needs a
 *     non-NULL name; "!no-such-part" can never equal a real part desc.
 *   - Its second loop matches part->mcuid against the entry's mcuid;
 *     conf files set mcuid to 0..2039 (or leave it at the -1 default),
 *     so 65535 never matches and no warning is emitted.
 *   - strutil.c's signature matcher skips entries whose sigs are all 0x00
 *     or all 0xff; the zero-filled dummy sigs are skipped.
 *   - avrpart.c / term.c / urclock.c / urbootautogen.c / developer_opts.c
 *     only call the lookup functions and handle a -1 ("not found")
 *     return with a clean error message.
 */

#include <stddef.h>
#include <stdint.h>

#include "libavrdude.h"

const Avrintel uP_table[1] = {
  {
    .name  = "!no-such-part",
    .mcuid = 0xFFFF
  }
};

int upidxmcuid(int mcuid) {
  (void)mcuid;
  return -1;
}

int upidxsig(const uint8_t *sigs) {
  (void)sigs;
  return -1;
}

int upidxname(const char *name) {
  (void)name;
  return -1;
}

int upmatchingsig(uint8_t sigs[3], char *p, size_t n) {
  (void)sigs;
  (void)p;
  (void)n;
  return -1;
}