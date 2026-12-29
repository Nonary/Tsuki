// Test-only MSVC companion. Run the same Python fixture in this process,
// so QProcess cancellation and pipe shutdown cannot orphan a helper.
#include <Python.h>
#include <vector>
#include <string>

int wmain(int argc, wchar_t **argv) {
  if (argc < 2) return 2;
  std::wstring program = argv[0];
  const auto pos = program.find_last_of(L"\\/");
  if (pos == std::wstring::npos) return 2;
  auto script = program.substr(0, pos + 1) + L"companion.py";
  wchar_t isolated[] = L"-I", noSite[] = L"-S", noCache[] = L"-B";
  std::vector<wchar_t*> args{argv[0], isolated, noSite, noCache, script.data()};
  args.insert(args.end(), argv + 1, argv + argc);
  args.push_back(nullptr);
  return Py_Main(int(args.size() - 1), args.data());
}
