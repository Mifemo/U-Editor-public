#ifndef TREE_SITTER_CPP_H
#define TREE_SITTER_CPP_H
typedef struct TSLanguage TSLanguage;
#ifdef __cplusplus
extern "C" {
#endif
const TSLanguage *tree_sitter_cpp(void);
#ifdef __cplusplus
}
#endif
#endif
