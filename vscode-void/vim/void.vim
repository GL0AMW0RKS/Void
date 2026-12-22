" Vim / Neovim syntax file for Void 1.0
if exists("b:current_syntax")
  finish
endif

syn keyword voidControl if elif else while loop for in match break continue return defer await as
syn keyword voidDecl fn async extern pub struct union enum trait impl type const import unsafe state query each put delete plan by tie component props template mount json main
syn keyword voidLogic and or not
syn keyword voidBool true false self
syn keyword voidType int float bool string char list vec tuple Result i8 i16 i32 i64 u8 u16 u32 u64 int8 int16 int32 int64 uint8 uint16 uint32 uint64
syn keyword voidBuiltin print write len push pop map has copy free sizeof alignof read_file write_file read_line args ok err is_ok err_code va_count va_arg sqrt abs to_int to_float min max sum

syn match voidDocComment "///.*$"
syn match voidLineComment "//.*$"
syn match voidHashComment "#.*$"
syn region voidBlockComment start="/\*" end="\*/"

syn region voidMultiString start=+"""+ end=+"""+
syn region voidString start=+"+ skip=+\\\\\|\\"+ end=+"+
syn match voidChar "'[^'\\]'\|'\\.'"
syn match voidNumber "\<\(0[xX][0-9a-fA-F_]\+\|0[bB][01_]\+\|0[oO][0-7_]\+\|[0-9][0-9_]*\(\.[0-9_]\+\)\?\)\>"

hi def link voidControl Conditional
hi def link voidDecl Keyword
hi def link voidLogic Operator
hi def link voidBool Boolean
hi def link voidType Type
hi def link voidBuiltin Function
hi def link voidDocComment SpecialComment
hi def link voidLineComment Comment
hi def link voidHashComment Comment
hi def link voidBlockComment Comment
hi def link voidMultiString String
hi def link voidString String
hi def link voidChar Character
hi def link voidNumber Number

let b:current_syntax = "void"
