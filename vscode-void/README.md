# Void Language Support

Syntax highlighting, file icons, bracket matching, and code snippets for the **Void 1.0** programming language (`.void`, `.vd`).

## Features

- Full Void 1.0 TextMate syntax highlighting (keywords, fixed-width types, string interpolation `${expr}`, multiline strings, `///` doc comments, traits, generics, unions, `async`/`await`, `state`/`query` DSL, and web `component` templates).
- Minimalist Void file icon for editor tabs and the Explorer file tree (`Void File Icons`).
- Auto-closing brackets/quotes, comment toggling, indentation rules, and code snippets (`fn`, `struct`, `union`, `trait`, `match`, `for`, `component`).
- Automatic local IDE installation and OS file icon registration (macOS Finder / Linux XDG / Windows) when installed via `void-lang`.

## Installation

### Automatic (Recommended)

Installing Void via npm or the native installer automatically detects and configures VS Code, VS Code Insiders, Cursor, Windsurf, Antigravity, Trae, Kiro, VSCodium, Positron, and Vim/Neovim:

```bash
npm install -g void-lang
voidc setup-ide
```

### Manual (VSIX)

```bash
code --install-extension void-lang-1.0.1.vsix
```

To use the Void icon theme in the Explorer file tree: open Command Palette (`Cmd+Shift+P` / `Ctrl+Shift+P`) → **Preferences: File Icon Theme** → **Void File Icons**.
