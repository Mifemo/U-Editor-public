#ifndef TREE_SITTER_MAKE_H
#define TREE_SITTER_MAKE_H
typedef struct TSLanguage TSLanguage;
#ifdef __cplusplus
extern "C" {
#endif
const TSLanguage *tree_sitter_make(void);
#ifdef __cplusplus
}
#endif
#endif
