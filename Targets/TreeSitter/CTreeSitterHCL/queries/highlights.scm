; U-Editor: written for this grammar (@tree-sitter-grammars/tree-sitter-hcl ships no highlights query). Modeled on
; the usual HCL/Terraform highlights. For the same node the later pattern wins.

(identifier) @variable

((variable_expr
  (identifier) @variable.builtin)
  (#any-of? @variable.builtin "var" "local" "module" "data" "path" "terraform" "each" "count" "self"))

; Blocks, attributes, calls

(block
  (identifier) @keyword)

(attribute
  (identifier) @property)

(object_elem
  key: (expression
    (variable_expr
      (identifier) @property)))

(get_attr
  (identifier) @property)

(function_call
  (identifier) @function)

; Literals

(comment) @comment

(numeric_lit) @number

(bool_lit) @boolean

(null_lit) @constant.builtin

[
  (quoted_template_start)
  (quoted_template_end)
  (template_literal)
] @string

[
  (heredoc_identifier)
  (heredoc_start)
] @punctuation.delimiter

[
  (template_interpolation_start)
  (template_interpolation_end)
  (template_directive_start)
  (template_directive_end)
  (strip_marker)
] @punctuation.special

; Keywords and operators

[
  "for"
  "endfor"
  "in"
] @repeat

[
  "if"
  "else"
  "endif"
] @conditional

[
  "!"
  "*"
  "/"
  "%"
  "+"
  "-"
  ">"
  ">="
  "<"
  "<="
  "=="
  "!="
  "&&"
  "||"
  "="
  "=>"
  "?"
  ":"
] @operator

[
  "{"
  "}"
  "("
  ")"
  "["
  "]"
] @punctuation.bracket

[
  "."
  ".*"
  ","
  "[*]"
  "<<"
  "<<-"
] @punctuation.delimiter

(ellipsis) @punctuation.special
