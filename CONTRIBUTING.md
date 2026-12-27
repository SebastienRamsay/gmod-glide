# Glide // Styled's Vehicle Base

Thank you for your interest in helping out. I'd like to mention a few things to check when you open a pull request:

- When you create a fork, make your changes in a separate branch. (Don't use `main`)
- If you know about bugs in your code, please mention them in the pull request.
- Your code can be a work-in-progress if you want others to help or need opinions, just make sure to mention that in the pull request.
- Follow the [CFC style guidelines](https://github.com/CFC-Servers/cfc_glua_style_guidelines). Optionally you can also install [glualint](https://github.com/FPtje/GLuaFixer) and it's extension to get warnings on your preferred text editor.
- Count your network variable slots before adding one. GMod gives every entity class 32 slots per
  network variable type, and `base_glide_car` already spends 31 of its 32 Floats (the tank uses the
  last one). A 33rd makes `NetworkVar` die inside `entity.lua` with `table index is nil`, which takes
  every Glide vehicle down. State that only the server simulates (tuning values, for example) belongs
  on the entity instead, with `ENT:OnEntityCopyTableFinish`/`ENT:OnDuplicated` saving it for the
  duplicator.