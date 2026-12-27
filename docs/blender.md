# Blender, controlled by the model

DeepSeek can build things in an open Blender window. It does not click: it sends Python scripts through the official
[Blender Lab MCP server](https://projects.blender.org/lab/blender_mcp), and it looks at screenshots and renders to check its work.

```
you → OpenCode → DeepSeek (port 8080)
         ↓ tools
     blender-mcp → add-on inside Blender (port 9876)
```

## Use

```bash
deepseek-fast-basalt start
blender-ai [file.blend]             # a second Blender command, with the connection on
cd ~/blender-ai && opencode         # only this folder knows the Blender tools
```

Write what you want in OpenCode, one thing at a time.

## Install

Tested with Blender 5.3.0, OpenCode 2.6.7 and commit `dbbf836` of the server (Blender 5.1 or newer is needed).

```bash
uv tool install "git+https://projects.blender.org/lab/blender_mcp.git@dbbf836#subdirectory=mcp"
git clone https://projects.blender.org/lab/blender_mcp.git && cd blender_mcp && git checkout dbbf836
blender -c extension build --source-dir addon/blender_mcp_addon --output-dir .
blender -c extension install-file mcp-1.0.0.zip --repo=user_default --enable

cd /path/to/deepseek_boost
ln -s "$PWD/scripts/blender-ai.sh" ~/.local/bin/blender-ai
mkdir -p ~/blender-ai && cp examples/blender-ai/* ~/blender-ai/     # correct the path of blender-mcp in opencode.json
```

Then switch **Auto Start** off in Blender under Preferences > Add-ons > MCP. Otherwise every Blender window accepts code from any program on
the computer. The model entry for OpenCode, with images and 256k context, is in [setup.md](setup.md#4-use-it-from-opencode).

`uvx blender-mcp` from PyPI is a different project with nearly the same name.

## Safety

The scripts can do anything Blender can. `blender-ai` runs Blender in a sandbox (`bubblewrap`) that can read files but write only to the project
folder, Blender's settings and caches; `~/.ssh`, `~/.gnupg` and `~/Documents` are hidden. This guards against accidents, not against an
attacker, and the network stays on. OpenCode is set to ask before terminal commands: in the first test, without questions, the model deleted
temporary files on its own.

## What was measured (2026-12-27, 1.75-bit)

| Test | Result |
|---|---|
| Does it see? | A generated picture with a red circle and a blue square was described correctly |
| Table, mug and apple with materials, lights, camera and render | Done in 24 minutes. It noticed a cut-off table leg in its own render and fixed it. 10,500 tokens of scripts and text, 17,300 of thinking |
| "Make the apple green, add a small blue book, check it, save" with the final setup | Correct in about 6.5 minutes. A terminal command was refused as intended, and it continued without it |
| Graphics memory left with the model loaded | About 0.6-1 GB on the desktop card. Blender took 0.3 GB empty and 1.4 GB in material preview |

What cost time in the first test:

- **Thinking.** Up to 8,200 tokens before one script, although `reasoning_effort` was `low`. The rule "do not plan the whole scene in advance" in
  [AGENTS.md](../examples/blender-ai/AGENTS.md) was added after this test.
- **A small context.** With a 49k input limit the chat got shorter several times in one task, probably because OpenCode replaced older parts with a
  summary, and thousands of tokens were read again. This is why the default is now 256k ([experiments.md](experiments.md#long-prompts-and-opencode)).
- **The tools.** They add about 5,000 tokens to every new chat, so they are set up in one folder only.
