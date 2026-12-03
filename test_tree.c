#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "rax.h"

static void insert_key(rax *tree, char *key) {
    assert(raxInsert(tree, (unsigned char *)key, strlen(key), key, NULL));
}

static void check_key(rax *tree, char *key, void *expected) {
    assert(raxFind(tree, (unsigned char *)key, strlen(key)) == expected);
}

static void remove_key(rax *tree, char *key) {
    void *removed = NULL;
    assert(raxRemove(tree, (unsigned char *)key, strlen(key), &removed));
    assert(removed == key);
    check_key(tree, key, raxNotFound);
    assert(!raxRemove(tree, (unsigned char *)key, strlen(key), NULL));
}

struct prefixes {
    void *data[4];
    size_t count;
};

static void collect_prefix(void *data, void *context) {
    struct prefixes *results = context;
    assert(results->count < sizeof(results->data) / sizeof(results->data[0]));
    results->data[results->count++] = data;
}

static void test_remove_last_key(void) {
    rax *tree = raxNew();
    assert(tree);
    char key[] = "/single/compressed/path";
    insert_key(tree, key);
    remove_key(tree, key);
    assert(raxSize(tree) == 0);
    assert(tree->numnodes == 1);
    insert_key(tree, key);
    check_key(tree, key, key);
    raxFree(tree);
}

static void test_remove_branch_and_prefix(void) {
    rax *tree = raxNew();
    assert(tree);
    char base[] = "/items";
    char prefix[] = "/items/amber";
    char descendant[] = "/items/amber/detail";
    char sibling[] = "/items/azure";
    char other[] = "/outside";
    insert_key(tree, base);
    insert_key(tree, prefix);
    insert_key(tree, descendant);
    insert_key(tree, sibling);
    insert_key(tree, other);

    remove_key(tree, prefix);
    check_key(tree, sibling, sibling);
    check_key(tree, descendant, descendant);
    remove_key(tree, sibling);
    check_key(tree, other, other);
    assert(raxSize(tree) == 3);

    struct prefixes results = {0};
    raxVisitPrefixes(tree, (unsigned char *)descendant, strlen(descendant), collect_prefix, &results);
    assert(results.count == 2);
    assert(results.data[0] == base && results.data[1] == descendant);

    insert_key(tree, sibling);
    check_key(tree, sibling, sibling);
    check_key(tree, descendant, descendant);
    assert(raxSize(tree) == 4);
    raxFree(tree);
}

int main(void) {
    test_remove_last_key();
    puts("ok - remove and reinsert the last key");
    test_remove_branch_and_prefix();
    puts("ok - remove a branch and a prefix key");
    return 0;
}
