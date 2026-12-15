part of '../zorphy_mcp_server.dart';

Map<String, dynamic> _text(String text) => {
  'content': [
    {'type': 'text', 'text': text},
  ],
};

Map<String, dynamic> _success(dynamic id, Map<String, dynamic> result) => {
  'jsonrpc': '2.0',
  'id': id,
  'result': result,
};

Map<String, dynamic> _error(dynamic id, int code, String message) => {
  'jsonrpc': '2.0',
  'id': id,
  'error': {'code': code, 'message': message},
};
