# test_firmware_pin.cmake
#
# cmake/firmware.cmake on scratch git repositories standing in for a
# pico-thing-video checkout: pinning it, then what a build stamps as the
# checkout moves away from the pin (a commit beside the sources, an edit, an
# untracked header, a new commit, a pin it lacks, no git at all).
#
#   cmake -DSCRIPT=<cmake/firmware.cmake> -DWORK=<scratch dir> -P this

cmake_minimum_required(VERSION 3.21)

set_property(GLOBAL PROPERTY failures 0)
function(fail what)
	message(SEND_ERROR "FAIL: ${what}")
	get_property(n GLOBAL PROPERTY failures)
	math(EXPR n "${n} + 1")
	set_property(GLOBAL PROPERTY failures ${n})
endfunction()
# Whether `text` matches the regular expression `re`.
function(matches text re what)
	if(NOT text MATCHES "${re}")
		fail("${what}")
	endif()
endfunction()
function(lacks text re what)
	if(text MATCHES "${re}")
		fail("${what}")
	endif()
endfunction()
function(ok rc what)
	if(NOT rc EQUAL 0)
		fail("${what}")
	endif()
endfunction()
function(refused rc what)
	if(rc EQUAL 0)
		fail("${what}")
	endif()
endfunction()

file(REMOVE_RECURSE "${WORK}")
set(FW "${WORK}/fw")
set(LOCK "${WORK}/fw.lock")
set(OUT "${WORK}/stamp.h")
file(MAKE_DIRECTORY "${FW}/src" "${FW}/include")

function(git)
	execute_process(COMMAND git -C "${FW}" -c user.name=test
	    -c user.email=test@example.invalid -c commit.gpgsign=false
	    -c tag.gpgsign=false ${ARGN}
	    RESULT_VARIABLE rc OUTPUT_QUIET ERROR_VARIABLE err)
	if(NOT rc EQUAL 0)
		message(FATAL_ERROR "git ${ARGN}: ${err}")
	endif()
endfunction()

function(head out)
	execute_process(COMMAND git -C "${FW}" rev-parse HEAD
	    OUTPUT_VARIABLE h OUTPUT_STRIP_TRAILING_WHITESPACE)
	set(${out} "${h}" PARENT_SCOPE)
endfunction()

# Run the script; leaves its result, its messages and the stamp header.
function(run mode)
	execute_process(COMMAND ${CMAKE_COMMAND} -DMODE=${mode} -DPICOVIDEO=${FW}
	    -DLOCK=${LOCK} -DSOURCE=${WORK}/nowhere -DOUT=${OUT} -P ${SCRIPT}
	    RESULT_VARIABLE rc OUTPUT_VARIABLE o ERROR_VARIABLE e)
	set(rc "${rc}" PARENT_SCOPE)
	set(said "${o}${e}" PARENT_SCOPE)
	set(stamp "" PARENT_SCOPE)
	if(EXISTS "${OUT}")
		file(READ "${OUT}" s)
		set(stamp "${s}" PARENT_SCOPE)
	endif()
endfunction()

file(WRITE "${FW}/src/render.cpp" "int render;\n")
file(WRITE "${FW}/include/render.h" "extern int render;\n")
file(WRITE "${FW}/README.md" "firmware\n")
git(init -q)
git(add -A)
git(commit -q -m one)
git(tag SNAP-1)
head(pinned)
string(SUBSTRING "${pinned}" 0 7 short)

# Pinning writes the commit and its tag.
run(pin)
ok("${rc}" "pinning a clean checkout")
file(READ "${LOCK}" lock)
matches("${lock}" "\ncommit ${pinned}\n" "the lock names the commit")
matches("${lock}" "\ntag SNAP-1\n" "the lock names its tag")

# The pinned commit itself.
run(stamp)
ok("${rc}" "stamping")
matches("${stamp}" "FIRMWARE_SOURCES \"${short} \\(SNAP-1\\)\""
    "the pin is named with its tag")
matches("${stamp}" "FIRMWARE_PINNED 1" "the pin is pinned")
lacks("${said}" "Warning" "no warning at the pin")
matches("${stamp}" "COCO_THING_COMMIT \"unknown\""
    "coco-thing outside git is unknown")

# An unchanged stamp is not rewritten, so it rebuilds nothing.
execute_process(COMMAND touch -t 200001010000 "${OUT}")
run(stamp)
file(TIMESTAMP "${OUT}" when "%Y")
matches("${when}" "^2000$" "an unchanged stamp is left alone")

# A later commit that changes only the README compiles the same sources.
file(APPEND "${FW}/README.md" "more\n")
git(commit -q -a -m readme)
run(stamp)
matches("${stamp}" "FIRMWARE_PINNED 1" "a README commit still matches")
matches("${stamp}" "\"${short} \\(SNAP-1\\)\""
    "a README commit is stamped as the pin")

# An uncommitted edit to a source.
file(APPEND "${FW}/src/render.cpp" "int more;\n")
run(stamp)
matches("${stamp}" "FIRMWARE_PINNED 0" "an edit is not the pin")
matches("${stamp}" "\\+modified, not the pinned ${short} \\(SNAP-1\\)"
    "an edit is stamped modified, against the pin")
matches("${said}" "Warning" "an edit warns")
run(pin)
refused("${rc}" "pinning refuses uncommitted sources")
file(READ "${LOCK}" lock2)
if(NOT lock2 STREQUAL lock)
	fail("a refused pin leaves the lock alone")
endif()

# The edit, committed.
git(commit -q -a -m edit)
head(moved)
string(SUBSTRING "${moved}" 0 7 moved_short)
run(stamp)
matches("${stamp}" "FIRMWARE_PINNED 0" "a new commit is not the pin")
matches("${stamp}" "\"${moved_short}, not the pinned ${short}"
    "a new commit is stamped by its hash")
lacks("${stamp}" "modified" "a clean new commit is not modified")

# Pinned again, then an untracked header beside the sources.
run(pin)
ok("${rc}" "pinning the new commit")
run(stamp)
matches("${stamp}" "FIRMWARE_PINNED 1" "the new pin matches")
matches("${stamp}" "\"${moved_short}\"" "an untagged pin is its hash")
file(WRITE "${FW}/include/extra.h" "\n")
run(stamp)
matches("${stamp}" "FIRMWARE_PINNED 0" "an untracked header is not the pin")
file(REMOVE "${FW}/include/extra.h")

# A pin the checkout does not have.
file(WRITE "${LOCK}" "commit 0123456789abcdef0123456789abcdef01234567\n")
run(stamp)
matches("${stamp}" "FIRMWARE_PINNED 0" "a missing pin is not matched")
matches("${said}" "not in it" "a missing pin says so")

# A tree with no git at all.
file(REMOVE_RECURSE "${FW}/.git")
run(stamp)
matches("${stamp}" "FIRMWARE_PINNED 0" "a plain tree is not the pin")
matches("${stamp}" "\"unknown, not the pinned" "a plain tree is unknown")

# A lock that cannot be read stops the build.
file(WRITE "${LOCK}" "commit abc\n")
run(stamp)
refused("${rc}" "a short hash is refused")
file(REMOVE "${LOCK}")
run(stamp)
refused("${rc}" "a missing lock is refused")

get_property(failures GLOBAL PROPERTY failures)
if(failures GREATER 0)
	message(FATAL_ERROR "${failures} failed")
endif()
message(STATUS "firmware pin: all passed")
