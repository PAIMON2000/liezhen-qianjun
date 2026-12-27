extends RefCounted

# Generate silence in memory to test looping without shipping a music asset.
static func create() -> AudioStreamMP3:
	var frames := PackedByteArray()
	# MPEG-2 Layer III, 8 kbit/s, 16 kHz, mono. All samples are silent.
	frames.resize(36 * 1700)
	for offset in range(0, frames.size(), 36):
		frames[offset] = 0xff
		frames[offset + 1] = 0xf3
		frames[offset + 2] = 0x18
		frames[offset + 3] = 0xc4
	var stream := AudioStreamMP3.new()
	stream.data = frames
	stream.loop = true
	return stream
