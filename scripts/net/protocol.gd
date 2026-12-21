class_name TangdouProtocol
extends RefCounted

const BUILD := "tangdou-online-v1"
const MAX_MESSAGE_BYTES := 32768
const COLORS: PackedStringArray = ["red", "green", "blue", "yellow", "brown"]
const BEANS_PER_COLOR := 5
const QUEUE_LENGTH := 25
const RPS_CHOICES: PackedStringArray = ["rock", "paper", "scissors"]
const PHASES: PackedStringArray = ["lobby", "prep", "rps", "battle", "finished"]
const ROLES: PackedStringArray = ["p1", "p2", "spectator"]


static func is_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


static func is_uint(value: Variant) -> bool:
	return is_number(value) and float(value) >= 0.0 and float(value) <= 9007199254740991.0 and float(value) == floor(float(value))


static func valid_room(value: String) -> bool:
	if value.length() < 4 or value.length() > 8:
		return false
	for index: int in value.length():
		var ch := value.substr(index, 1)
		if ch not in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789":
			return false
	return true


static func valid_color(value: Variant) -> bool:
	return value is String and str(value) in COLORS


static func is_valid_arrangement(queue: Variant) -> bool:
	if not (queue is Array or queue is PackedStringArray):
		return false
	if queue.size() != QUEUE_LENGTH:
		return false
	var counts := {}
	for c: String in COLORS:
		counts[c] = 0
	for item: Variant in queue:
		if not valid_color(item):
			return false
		counts[str(item)] += 1
	for c: String in COLORS:
		if int(counts[c]) != BEANS_PER_COLOR:
			return false
	return true


static func make_preset_arrangement(kind: String) -> PackedStringArray:
	var result := PackedStringArray()
	match kind:
		"rainbow":
			for i: int in BEANS_PER_COLOR:
				for c: String in COLORS:
					result.append(c)
		"grouped":
			for c: String in COLORS:
				for i: int in BEANS_PER_COLOR:
					result.append(c)
		_:
			for c: String in COLORS:
				for i: int in BEANS_PER_COLOR:
					result.append(c)
			var rng := RandomNumberGenerator.new()
			rng.randomize()
			for i: int in range(result.size() - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp := result[i]
				result[i] = result[j]
				result[j] = tmp
	return result


static func apply_kick_from_bottom(queue: Array, color: String) -> Dictionary:
	var hit_index := -1
	for i: int in queue.size():
		if str(queue[i]) == color:
			hit_index = i
			break
	if hit_index < 0:
		return {"hit": false, "hit_index": -1, "kicked_count": 0, "kicked": [], "remaining": queue.duplicate()}
	var kicked := queue.slice(0, hit_index + 1)
	var remaining := queue.slice(hit_index + 1)
	return {"hit": true, "hit_index": hit_index, "kicked_count": kicked.size(), "kicked": kicked, "remaining": remaining}


static func parse_packet(text: String) -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_MESSAGE_BYTES:
		return {}
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return {}
	var raw: Variant = parser.data
	if not raw is Dictionary or raw.get("type") not in ["welcome", "state", "error", "pong", "voice_signal"]:
		return {}
	return raw


static func decode(text: String, room: String, last_seq: int) -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_MESSAGE_BYTES:
		return {}
	var raw: Variant = parse_packet(text)
	if not raw is Dictionary or raw.get("marker") != BUILD or raw.get("room") != room:
		return {}
	var msg_type := str(raw.get("type", ""))
	if msg_type == "pong":
		return raw
	if msg_type == "error":
		var code := str(raw.get("code", ""))
		return raw if code in ["invalid_message", "invalid_arrangement", "voice_peer_offline", "voice_busy", "invalid_takeover_code", "grace_not_expired"] else {}
	if msg_type == "voice_signal":
		var call_id := str(raw.get("call_id", ""))
		var from_role := str(raw.get("from", ""))
		var signal_type := str(raw.get("signal_type", ""))
		if call_id.is_empty() or call_id.length() > 64 or from_role not in ["p1", "p2"]:
			return {}
		if signal_type in ["offer", "answer"]:
			var sdp: Variant = raw.get("sdp")
			if not sdp is String or str(sdp).is_empty() or str(sdp).length() > 24576:
				return {}
			return raw
		if signal_type == "ice":
			var cand: Variant = raw.get("candidate")
			if cand != null and not cand is Dictionary:
				return {}
			return raw
		return {}
	if msg_type == "welcome":
		if str(raw.get("role", "")) not in ROLES or not raw.get("resume_token") is String:
			return {}
		var token_str := str(raw.resume_token)
		if token_str.length() > 128 or (raw.role != "spectator" and token_str.length() < 16):
			return {}
		var rules: Variant = raw.get("rules")
		if not rules is Dictionary:
			return {}
		if int(rules.get("queue_length", 0)) != QUEUE_LENGTH or int(rules.get("beans_per_color", 0)) != BEANS_PER_COLOR:
			return {}
		return raw
	if msg_type != "state":
		return {}
	if not is_uint(raw.get("seq")) or int(raw.seq) <= last_seq:
		return {}
	var phase := str(raw.get("phase", ""))
	if phase not in PHASES:
		return {}
	if not raw.get("players") is Dictionary or not raw.get("event") is Dictionary:
		return {}
	for side: String in ["p1", "p2"]:
		var seat: Variant = raw.players.get(side)
		if not seat is Dictionary or not seat.get("connected") is bool or not seat.get("name") is String:
			return {}
	if not is_uint(raw.event.get("seq")):
		return {}
	if raw.has("voice"):
		var voice_val: Variant = raw.get("voice")
		if not voice_val is Dictionary:
			return {}
		if str(voice_val.get("status", "")) not in ["idle", "ringing", "active"]:
			return {}
	match phase:
		"prep":
			if not raw.get("prep") is Dictionary or not is_uint(raw.prep.get("remaining_ms")):
				return {}
		"rps":
			if not raw.get("rps") is Dictionary or not is_uint(raw.rps.get("round")):
				return {}
		"battle":
			if not raw.get("battle") is Dictionary:
				return {}
			if str(raw.battle.get("current_turn", "")) not in ["p1", "p2"]:
				return {}
			if not raw.battle.get("your_attacks") is Array or not raw.battle.get("turn_timeline") is Array:
				return {}
		"finished":
			if not raw.get("reveal") is Dictionary:
				return {}
			if str(raw.reveal.get("winner", "")) not in ["p1", "p2"]:
				return {}
			if not raw.reveal.get("initial_queues") is Dictionary or not raw.reveal.get("battle_log") is Array:
				return {}
	return raw
