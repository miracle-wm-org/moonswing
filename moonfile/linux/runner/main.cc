#include "my_application.h"

#include <cstring>

int main(int argc, char** argv) {
  // A chooser that answers ends the process itself, with 0 or 1. Getting
  // back here from one means its window was closed instead, which is a
  // cancel: 1, as `moonfile --pick` promises.
  bool picking = false;
  for (int i = 1; i < argc; i++) {
    if (std::strcmp(argv[i], "--pick") == 0) picking = true;
  }
  g_autoptr(MyApplication) app = my_application_new();
  int status = g_application_run(G_APPLICATION(app), argc, argv);
  return status == 0 && picking ? 1 : status;
}
