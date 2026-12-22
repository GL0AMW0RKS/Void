# VoidLang Showcase Architecture

## Overall Idea
- A single Void-led showcase project.
- A local site on port 3000 for introduction and downloads.
- Bridge folders for asm/c/cpp/csharp/go/html/java/javascript/php/python/rust/typescript/lua.
- Future direction: multi-front-end syntax shells lowered into Void IR and linked against one runtime.

## Launcher Concept
- A desktop-facing entry can expose a button.
- The button opens `cmd` and runs the local site launcher on port 3000.
- The current example provides `..\scripts\start_site.cmd` as the concrete first step.
