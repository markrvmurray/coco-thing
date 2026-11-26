# firmware.cmake
#
# Which pico-thing-video sources a build compiles.
#
# coco-thing compiles the firmware's sources from a separate checkout
# (PICOVIDEO). The commit they are meant to come from is pinned in
# pico-thing-video.lock, so a coco-thing commit names the firmware it was
# built and tested against. The checkout may hold anything (another commit,
# uncommitted edits) because working on both at once needs that; so every
# build compares what it compiles against the pin, says so loudly when they
# differ, and stamps the result into the app for its About box.
#
# Only src/ and include/ are compared: they are all the build reads from the
# checkout, so a firmware commit that changes only its README still matches.
#
# Run as a script:
#   cmake -DMODE=stamp -DPICOVIDEO=<tree> -DLOCK=<lock> -DSOURCE=<coco-thing>
#         -DOUT=<header> -P firmware.cmake
#       writes OUT, a header defining FIRMWARE_SOURCES, FIRMWARE_PINNED and
#       COCO_THING_COMMIT, rewriting it only when its contents change.
#   cmake -DMODE=pin -DPICOVIDEO=<tree> -DLOCK=<lock> -P firmware.cmake
#       pins the checkout's HEAD, and any tags on it, into LOCK. It refuses
#       while src/ or include/ hold uncommitted changes, which no commit
#       could name.
#
# The lock holds a "commit <40 hex digits>" line and "tag <name>" lines,
# which name the commit for people (tags are never moved, so the commit is
# what is checked). Lines starting with # are comments.

cmake_minimum_required(VERSION 3.21)

set(FIRMWARE_PATHS src include)

function(_fw_git dir out)
	execute_process(COMMAND git -C "${dir}" ${ARGN}
	    RESULT_VARIABLE rc OUTPUT_VARIABLE o ERROR_QUIET
	    OUTPUT_STRIP_TRAILING_WHITESPACE)
	if(rc EQUAL 0)
		set(${out} "${o}" PARENT_SCOPE)
	else()
		set(${out} "" PARENT_SCOPE)
	endif()
	set(${out}_RC ${rc} PARENT_SCOPE)
endfunction()

# Whether `dir` is the top of a git work tree (not merely inside one).
function(_fw_is_checkout dir out)
	_fw_git("${dir}" prefix rev-parse --show-prefix)
	if(prefix_RC EQUAL 0 AND prefix STREQUAL "")
		set(${out} TRUE PARENT_SCOPE)
	else()
		set(${out} FALSE PARENT_SCOPE)
	endif()
endfunction()

# Whether the working tree's src/ and include/ equal those of `rev`,
# counting uncommitted edits and untracked files.
function(_fw_same_as dir rev out)
	execute_process(COMMAND git -C "${dir}" diff --quiet "${rev}" --
	    ${FIRMWARE_PATHS} RESULT_VARIABLE rc OUTPUT_QUIET ERROR_QUIET)
	_fw_git("${dir}" untracked ls-files --others --exclude-standard --
	    ${FIRMWARE_PATHS})
	if(rc EQUAL 0 AND untracked STREQUAL "")
		set(${out} TRUE PARENT_SCOPE)
	else()
		set(${out} FALSE PARENT_SCOPE)
	endif()
endfunction()

function(_fw_read_lock lock commit_out tags_out)
	if(NOT EXISTS "${lock}")
		message(FATAL_ERROR "${lock} is missing: it pins the "
		    "pico-thing-video commit this tree builds against")
	endif()
	file(STRINGS "${lock}" lines)
	set(commit "")
	set(tags "")
	foreach(l IN LISTS lines)
		if(l MATCHES "^commit +([0-9a-f]+) *$")
			set(commit "${CMAKE_MATCH_1}")
		elseif(l MATCHES "^tag +([^ ]+) *$")
			list(APPEND tags "${CMAKE_MATCH_1}")
		elseif(NOT l MATCHES "^ *(#.*)?$")
			message(FATAL_ERROR "${lock}: cannot read \"${l}\"")
		endif()
	endforeach()
	string(LENGTH "${commit}" n)
	if(NOT n EQUAL 40)
		message(FATAL_ERROR "${lock} names no full commit hash")
	endif()
	set(${commit_out} "${commit}" PARENT_SCOPE)
	set(${tags_out} "${tags}" PARENT_SCOPE)
endfunction()

# "80ef18e (SNAPSHOT-20261125)", or the bare short hash with no tags.
function(_fw_name commit tags out)
	string(SUBSTRING "${commit}" 0 7 s)
	if(tags)
		list(JOIN tags ", " t)
		set(s "${s} (${t})")
	endif()
	set(${out} "${s}" PARENT_SCOPE)
endfunction()

# Escape `s` for a C string literal.
function(_fw_c_string s out)
	string(REPLACE "\\" "\\\\" s "${s}")
	string(REPLACE "\"" "\\\"" s "${s}")
	set(${out} "\"${s}\"" PARENT_SCOPE)
endfunction()

function(firmware_stamp picovideo lock source out)
	_fw_read_lock("${lock}" pin pin_tags)
	_fw_name("${pin}" "${pin_tags}" pinned)

	_fw_is_checkout("${picovideo}" checkout)
	set(matches FALSE)
	if(NOT checkout)
		set(sources "unknown")
		string(CONCAT why "${picovideo} is not a git checkout, so "
		    "whether it holds the pinned sources cannot be told")
	else()
		_fw_git("${picovideo}" head rev-parse HEAD)
		_fw_git("${picovideo}" head_tags tag --points-at HEAD)
		string(REPLACE "\n" ";" head_tags "${head_tags}")
		_fw_git("${picovideo}" have cat-file -t "${pin}^{commit}")
		if(have STREQUAL "commit")
			_fw_same_as("${picovideo}" "${pin}" matches)
		endif()
		_fw_same_as("${picovideo}" HEAD clean)
		_fw_name("${head}" "${head_tags}" sources)
		if(NOT clean)
			string(SUBSTRING "${head}" 0 7 sources)
			set(sources "${sources}+modified")
		endif()
		if(have STREQUAL "commit")
			set(why "its src/ and include/ differ from the pinned commit's")
		else()
			set(why "the pinned commit is not in it (fetch it)")
		endif()
	endif()

	if(matches)
		set(sources "${pinned}")
		message(STATUS "pico-thing-video: the pinned sources, ${pinned}")
	else()
		set(sources "${sources}, not the pinned ${pinned}")
		message(WARNING "pico-thing-video at ${picovideo} is ${sources}: "
		    "${why}. This build is not the one pico-thing-video.lock "
		    "describes; its About box says so. Check out the pinned "
		    "commit, or pin this one with "
		    "`cmake --build <build> --target pin-firmware`.")
	endif()

	# coco-thing's own commit, so a report names both halves.
	_fw_git("${source}" self rev-parse --short HEAD)
	if(self STREQUAL "")
		set(self "unknown")
	else()
		execute_process(COMMAND git -C "${source}" status --porcelain
		    --untracked-files=no OUTPUT_VARIABLE dirty ERROR_QUIET)
		if(NOT dirty STREQUAL "")
			set(self "${self}+modified")
		endif()
	endif()

	_fw_c_string("${sources}" c_sources)
	_fw_c_string("${self}" c_self)
	if(matches)
		set(p 1)
	else()
		set(p 0)
	endif()
	set(text "/* Generated by cmake/firmware.cmake at each build. */\n"
	    "#define FIRMWARE_SOURCES ${c_sources}\n"
	    "#define FIRMWARE_PINNED ${p}\n"
	    "#define COCO_THING_COMMIT ${c_self}\n")
	string(JOIN "" text ${text})
	set(old "")
	if(EXISTS "${out}")
		file(READ "${out}" old)
	endif()
	# Rewrite only on a change, so an unchanged stamp rebuilds nothing.
	if(NOT old STREQUAL text)
		file(WRITE "${out}" "${text}")
	endif()
endfunction()

function(firmware_pin picovideo lock)
	_fw_is_checkout("${picovideo}" checkout)
	if(NOT checkout)
		message(FATAL_ERROR "${picovideo} is not a git checkout: there is "
		    "no commit to pin")
	endif()
	_fw_same_as("${picovideo}" HEAD clean)
	if(NOT clean)
		message(FATAL_ERROR "${picovideo} has uncommitted changes in "
		    "src/ or include/: commit them, then pin")
	endif()
	_fw_git("${picovideo}" head rev-parse HEAD)
	_fw_git("${picovideo}" tags tag --points-at HEAD)
	string(REPLACE "\n" ";" tags "${tags}")

	set(text "# The pico-thing-video commit whose src/ and include/ coco-thing\n"
	    "# compiles. Every build compares PICOVIDEO's against it. Pin the\n"
	    "# checkout's commit with: cmake --build build --target pin-firmware\n"
	    "commit ${head}\n")
	foreach(t IN LISTS tags)
		list(APPEND text "tag ${t}\n")
	endforeach()
	string(JOIN "" text ${text})
	file(WRITE "${lock}" "${text}")
	_fw_name("${head}" "${tags}" name)
	message(STATUS "Pinned pico-thing-video ${name} in ${lock}")
endfunction()

if(CMAKE_SCRIPT_MODE_FILE STREQUAL CMAKE_CURRENT_LIST_FILE)
	if(MODE STREQUAL "stamp")
		firmware_stamp("${PICOVIDEO}" "${LOCK}" "${SOURCE}" "${OUT}")
	elseif(MODE STREQUAL "pin")
		firmware_pin("${PICOVIDEO}" "${LOCK}")
	else()
		message(FATAL_ERROR "MODE must be stamp or pin")
	endif()
endif()
