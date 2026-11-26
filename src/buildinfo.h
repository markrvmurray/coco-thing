/*
 * buildinfo.h
 *
 * What this build was made from: coco-thing's own commit, and the
 * pico-thing-video sources it compiled, compared with the commit pinned in
 * pico-thing-video.lock (cmake/firmware.cmake stamps both at each build).
 * The About box shows them, so a screenshot or a report names both halves.
 */

#pragma once

#include <QString>

/* "80ef18e (SNAPSHOT-20261125)" when the pinned sources were compiled;
 * otherwise what was, then ", not the pinned ...". */
const char *buildinfo_firmware();
/* Whether the compiled firmware sources are the pinned commit's. */
bool buildinfo_firmware_pinned();
/* coco-thing's short commit hash, "+modified" if the tree had edits. */
const char *buildinfo_commit();
/* The About box's text. */
QString buildinfo_about();
