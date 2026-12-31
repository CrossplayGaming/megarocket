# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
# Reference: Omnispeak's Galaxy saves and the Keen Dreams loader in ReflectionHLE.
extends RefCounted
## Galaxy and Dreams both store three length-prefixed RLEW planes, then
## 38-word objects. Check the whole stream before replacing the live level.

const TAG: int = 0xABCD
const OBJECT_BYTES: int = 76
const NEXT_OFFSET: int = 72


## Return the start of the first object for the engine's player check,
## or -1 if any of the three planes or the object chain is incomplete.
static func objects_start(bytes: PackedByteArray, pos: int, cells: int, max_objects: int) -> int:
	if pos < 0 or cells <= 0 or cells * 2 > 0xFFFF:
		return -1
	for plane: int in range(3):
		if pos + 2 > bytes.size():
			return -1
		var size: int = bytes.decode_u16(pos)
		pos += 2
		var end: int = pos + size
		if (size & 1) != 0 or end > bytes.size():
			return -1
		var remaining: int = cells
		while pos < end:
			var value: int = bytes.decode_u16(pos)
			pos += 2
			if value == TAG:
				if pos + 4 > end:
					return -1
				var count: int = bytes.decode_u16(pos)
				if count == 0:
					return -1
				remaining -= count
				pos += 4    # count and repeated value
			else:
				remaining -= 1
			if remaining < 0:
				return -1
		if remaining != 0:
			return -1

	# Both loaders always read Keen and the score box. DOS stored actual
	# pointers in "next", while the ports write 1 for any non-null pointer.
	var left: int = bytes.size() - pos
	if left < 2 * OBJECT_BYTES or left > max_objects * OBJECT_BYTES or left % OBJECT_BYTES != 0:
		return -1
	var first: int = pos
	while pos < bytes.size():
		var linked: bool = bytes.decode_u16(pos + NEXT_OFFSET) != 0
		pos += OBJECT_BYTES
		if linked != (pos < bytes.size()):
			return -1
	return first
