extends "res://scripts/http_api.gd"

var request_nodes_created := 0
var dispatch_count := 0
var last_method := -1
var last_route := ""


func _create_request(timeout_ms: int = -1) -> HTTPRequest:
	request_nodes_created += 1
	return super._create_request(timeout_ms)


func _dispatch_http_request(_http: HTTPRequest, _url: String, _headers: Array, method: int, _body: String) -> int:
	dispatch_count += 1
	last_method = method
	return ERR_CANT_CONNECT
