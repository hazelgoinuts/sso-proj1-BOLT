#include <stdio.h>
#include <stdlib.h>
#include <string.h>
struct node { struct node *next; int key; char name[16]; };
static struct node *push(struct node *h, int k) {
  struct node *n = malloc(sizeof *n);
  n->next = h; n->key = k; snprintf(n->name, sizeof n->name, "n%d", k);
  return n;
}
int main(int argc, char **argv) {
  struct node *h = 0; long sum = 0;
  for (int i = 0; i < (argc > 1 ? atoi(argv[1]) : 100); i++) h = push(h, i * 7 % 13);
  for (struct node *n = h; n; n = n->next) sum += n->key + (long)strlen(n->name);
  printf("%ld\n", sum);
  return 0;
}
