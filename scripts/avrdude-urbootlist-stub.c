/*
 * avrdude-urbootlist-stub.c — replacement for avrdude's auto-generated
 * urbootlist.c (~5.7MB of compiled template data on arm64, v8.3).
 *
 * The generated file carries the urboot bootloader template list for
 * UPDI/AVR8X parts, consulted only by the urbootautogen flow (downloading
 * a urboot bootloader onto a part via urclock). QMK Toolbox never uses
 * that flow: it programs via usbasp, usbtiny, avr109 and avrisp only.
 * nm across every object file confirms the only symbols referenced
 * outside urbootlist.c are the two functions below, both called solely
 * from urbootautogen.c, which handles a "no template" result cleanly.
 *
 * scripts/build-flashutils-arm64.sh (target: avrdude) copies this file
 * over src/urbootlist.c before building.
 */

#include <stddef.h>
#include <stdint.h>

#include "libavrdude.h"

int urbootexists(const char *mcu, const char *io, const char *blt, int req_feats) {
  (void)mcu;
  (void)io;
  (void)blt;
  (void)req_feats;
  return 0;
}

Urboot_template **urboottemplate(const Avrintel *up, const char *mcu, const char *io,
    const char *blt, int req_feat, int req_ulevel, int showall, int *np, int silent) {
  (void)up;
  (void)mcu;
  (void)io;
  (void)blt;
  (void)req_feat;
  (void)req_ulevel;
  (void)showall;
  (void)np;
  (void)silent;
  return NULL;
}