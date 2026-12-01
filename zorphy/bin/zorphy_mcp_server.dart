#!/usr/bin/env dart

/// Zorphy MCP server entry point. The implementation lives in lib/src/mcp so
/// the v3 tool schemas and code_builder-backed handlers stay testable.
library;

import 'package:zorphy/src/mcp/zorphy_mcp_server.dart' as server;

Future<void> main(List<String> args) => server.main(args);
