; U-Editor: written for this grammar (tree-sitter-graphql ships no highlights query). For the same node the later
; pattern wins.

(name) @variable

(comment) @comment

; Definitions and types

(operation_definition
  (name) @function)

(fragment_name
  (name) @function)

[
  (object_type_definition (name) @type)
  (interface_type_definition (name) @type)
  (union_type_definition (name) @type)
  (enum_type_definition (name) @type)
  (input_object_type_definition (name) @type)
  (scalar_type_definition (name) @type)
  (object_type_extension (name) @type)
  (interface_type_extension (name) @type)
  (union_type_extension (name) @type)
  (enum_type_extension (name) @type)
  (input_object_type_extension (name) @type)
  (scalar_type_extension (name) @type)
  (named_type (name) @type)
  (union_member_types (named_type (name) @type))
]

; Fields, arguments, variables, values

(field
  (name) @property)

(field
  (alias
    (name) @label))

(field_definition
  (name) @property)

(input_value_definition
  (name) @property)

(argument
  (name) @property)

(object_field
  (name) @property)

(variable
  (name) @variable.parameter)

(enum_value
  (name) @constant)

(directive
  (name) @attribute)

(directive_definition
  (name) @attribute)

"@" @attribute

[
  (int_value)
  (float_value)
] @number

(boolean_value) @boolean

(null_value) @constant.builtin

(string_value) @string

(description) @string

; Keywords

[
  "query"
  "mutation"
  "subscription"
  "fragment"
  "on"
  "type"
  "interface"
  "union"
  "enum"
  "scalar"
  "input"
  "schema"
  "extend"
  "implements"
  "directive"
  "repeatable"
] @keyword

(operation_type) @keyword

[
  "QUERY"
  "MUTATION"
  "SUBSCRIPTION"
  "FIELD"
  "FRAGMENT_DEFINITION"
  "FRAGMENT_SPREAD"
  "INLINE_FRAGMENT"
  "VARIABLE_DEFINITION"
  "SCHEMA"
  "SCALAR"
  "OBJECT"
  "FIELD_DEFINITION"
  "ARGUMENT_DEFINITION"
  "INTERFACE"
  "UNION"
  "ENUM"
  "ENUM_VALUE"
  "INPUT_OBJECT"
  "INPUT_FIELD_DEFINITION"
] @constant.builtin

; Punctuation

[
  "!"
  "="
  "&"
  "|"
] @operator

"..." @punctuation.special

"$" @punctuation.special

[
  ":"
  (comma)
] @punctuation.delimiter

[
  "("
  ")"
  "["
  "]"
  "{"
  "}"
] @punctuation.bracket
