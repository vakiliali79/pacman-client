class_name NetTransport
extends RefCounted
## Transport abstraction. Gameplay code only sees peers (ints) and byte packets,
## so ENet, raw UDP and Nakama match data are interchangeable (docs/05 §5).
## Clients use peer id SERVER_PEER for the server.

const EV_CONNECT := 0
const EV_DISCONNECT := 1
const EV_PACKET := 2
const SERVER_PEER := 1

## Application payload bytes (headers excluded) for comparisons.
var payload_sent: int = 0
var payload_recv: int = 0
var packets_sent: int = 0
var packets_recv: int = 0


## Returns [[kind, peer, bytes], ...] since the last poll.
func poll() -> Array:
	return []


func send(_peer: int, _bytes: PackedByteArray, _reliable: bool) -> void:
	pass


func disconnect_peer(_peer: int) -> void:
	pass


func close() -> void:
	pass


## Bytes on the wire including transport headers, if the transport can tell.
func wire_bytes() -> Dictionary:
	return {"sent": -1, "recv": -1}


func _count_send(bytes: PackedByteArray) -> void:
	payload_sent += bytes.size()
	packets_sent += 1


func _count_recv(bytes: PackedByteArray) -> void:
	payload_recv += bytes.size()
	packets_recv += 1
