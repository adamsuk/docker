# Open WebUI

## Purpose
Chat interface for Ollama LLMs. Web-based UI for interacting with local AI models.

## Key Files
- `open-webui/` - Application data and user data
- `mcpo-config.json` - MCP (Model Context Protocol) configuration

## Access
- Port: 8089 (WebUI), 8088 (MCP)
- URL: http://server:8089

## Dependencies
- Ollama (LLM backend)

## Important Notes
- Two services: open-webui (chat) and mcpo (MCP server)
- MCP server uses API key: `ToP-SeCReT`
- Uses `openui-docker` network
- Can connect to multiple Ollama instances. Connections (Admin UI → Settings → Connections) include mypc's GPU Ollama at `http://192.168.68.95:11434` (see `ollama/AGENTS.md`)
- Auth can be enabled/disabled via environment
- Web search: SearXNG on mypc (`searxng/`) at `http://192.168.68.95:8890/search?q=<query>`, set in Admin → Settings → Web Search. The mypc Ollama chat models (gemma4:e4b, qwen3:8b, llama3.1:8b, deepseek-r1:8b, qwen2.5-coder:7b/1.5b) have model entries with Web Search as a default feature, so new chats with them search automatically (Admin → Settings → Models; stored in the DB, not here)
- Web search result handling (Admin → Settings → Web Search, stored in DB): **Bypass Embedding and Retrieval = on**, **Bypass Web Loader = on** (SearXNG snippets only), **Search Result Count = 6**. Why: in 0.9.6 the chat retrieval step returned 0 sources, and full-page loading overflowed the then-16k (now 20k) context of the mypc models (Ollama 400 "prompt is longer than the context length").
- Arena Model (Admin → Settings → Evaluations) is turned off: it routed chats to a random model and bypassed per-model defaults
