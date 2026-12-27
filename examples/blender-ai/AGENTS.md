# Working in Blender

You control the Blender window that is already open, through the `blender_*` tools. The user is watching it.

- Build one object at a time with a short script, so the user sees progress. Do not plan the whole scene in advance.
- Look at a screenshot of the 3D viewport after each important step, and fix what looks wrong.
- When a script fails, read the error and look the function up with `blender_search_api_docs` instead of guessing.
- Do not clear the scene or delete objects that you did not create, unless the user asked for it.
- Save files only inside this folder, under a new name, never over an existing file unless the user asked for it.
- Do not touch the `tmp` folder. Do not delete files.
- Use the EEVEE renderer, or Cycles on the CPU. The language model fills the graphics cards, so Cycles on the GPU can run out of memory.
