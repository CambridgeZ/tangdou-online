extends RefCounted
## Synthesize a short cue once, cache it, and play through the game's existing
## SFX manager. PCM WAV supports Web sample playback without a live generator.

static func tone(frequency_hz: float = 440.0, duration_seconds: float = 0.12, gain: float = 0.2, end_frequency_hz: float = -1.0, sample_rate: int = 22050) -> AudioStreamWAV:
	var rate: int = clampi(sample_rate, 8000, 48000)
	var duration: float = clampf(duration_seconds if is_finite(duration_seconds) else 0.12, 0.01, 2.0)
	var amplitude: float = clampf(gain if is_finite(gain) else 0.0, 0.0, 1.0)
	var start_hz: float = clampf(frequency_hz if is_finite(frequency_hz) else 440.0, 20.0, float(rate) * 0.45)
	var end_hz: float = clampf(end_frequency_hz, 20.0, float(rate) * 0.45) if is_finite(end_frequency_hz) and end_frequency_hz > 0.0 else start_hz
	var frames: int = maxi(2, roundi(duration * rate))
	var bytes := PackedByteArray()
	bytes.resize(frames * 2)
	var phase: float = 0.0
	var attack_frames: float = minf(rate * 0.005, frames * 0.25)
	var release_frames: float = minf(rate * 0.015, frames * 0.5)
	for index in range(frames):
		var progress: float = float(index) / float(frames - 1)
		var envelope: float = minf(1.0, minf(index / attack_frames, (frames - 1 - index) / release_frames))
		var sample: int = roundi(sin(phase) * amplitude * envelope * 32767.0)
		bytes.encode_s16(index * 2, sample)
		phase += TAU * lerpf(start_hz, end_hz, progress) / float(rate)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = bytes
	return stream


static func alarm_beep(sample_rate: int = 22050) -> AudioStreamWAV:
	# 清脆的双脉冲桌面警报音（988Hz + 1318Hz），用于最后 5 秒催促出招
	var rate: int = clampi(sample_rate, 8000, 48000)
	var duration := 0.22
	var frames: int = maxi(2, roundi(duration * rate))
	var bytes := PackedByteArray()
	bytes.resize(frames * 2)
	var phase_a := 0.0
	var phase_b := 0.0
	for index in range(frames):
		var t: float = float(index) / float(rate)
		var env := 0.0
		var hz := 988.0
		if t < 0.085:
			var local_t := t / 0.085
			env = sin(local_t * PI)
			hz = 988.0
		elif t >= 0.115 and t < 0.215:
			var local_t := (t - 0.115) / 0.10
			env = sin(local_t * PI)
			hz = 1318.5
		phase_a += TAU * hz / float(rate)
		phase_b += TAU * (hz * 2.0) / float(rate)
		var wave := (sin(phase_a) * 0.78 + sin(phase_b) * 0.22) * env * 0.42
		bytes.encode_s16(index * 2, clampi(roundi(wave * 32767.0), -32767, 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = bytes
	return stream


static func timeout_buzzer(sample_rate: int = 22050) -> AudioStreamWAV:
	# 柔和的两段下行提示音，表示 60 秒思考超时自动放弃本回合
	var rate: int = clampi(sample_rate, 8000, 48000)
	var duration := 0.30
	var frames: int = maxi(2, roundi(duration * rate))
	var bytes := PackedByteArray()
	bytes.resize(frames * 2)
	var phase := 0.0
	for index in range(frames):
		var t: float = float(index) / float(rate)
		var progress := clampf(t / duration, 0.0, 1.0)
		var hz := 520.0 if t < 0.13 else 330.0
		var env := minf(1.0, minf(t / 0.01, (duration - t) / 0.04))
		if t >= 0.12 and t < 0.14:
			env *= 0.2
		phase += TAU * hz / float(rate)
		var wave := (sin(phase) * 0.8 + sin(phase * 3.0) * 0.12) * env * 0.34 * (1.0 - progress * 0.15)
		bytes.encode_s16(index * 2, clampi(roundi(wave * 32767.0), -32767, 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	stream.data = bytes
	return stream
