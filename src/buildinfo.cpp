/*
 * buildinfo.cpp
 *
 * See buildinfo.h. Only this unit includes the stamp, so a new stamp
 * recompiles this file alone.
 */

#include "buildinfo.h"

#include "firmware_stamp.h"

const char *
buildinfo_firmware()
{
	return FIRMWARE_SOURCES;
}

bool
buildinfo_firmware_pinned()
{
	return FIRMWARE_PINNED;
}

const char *
buildinfo_commit()
{
	return COCO_THING_COMMIT;
}

QString
buildinfo_about()
{
	QString s = QString("coco-thing %1 (%2)\n\n"
	    "A terminal for the Pico-Thing's console.\n\n"
	    "Firmware sources: pico-thing-video %3")
	    .arg(COCO_THING_VERSION, buildinfo_commit(), buildinfo_firmware());

	if (!buildinfo_firmware_pinned())
		s += "\n\nThis build did not compile the firmware sources "
		    "pinned in pico-thing-video.lock.";
	return s;
}
