# Rattle → Windows x64 bez CRT
## Zadanie dla agenta implementującego port

**Wynik pierwszego wydania** — zmodyfikowany kompilator Rattle budowany na Linuksie x86-64, który z pliku źródłowego Rattle tworzy bezpośrednio samodzielny konsolowy PE32+ dla Windows x64. Użytkownik kopiuje sam plik EXE na Windows i uruchamia go bez WSL, instalacji Rattle, Visual C++ Redistributable i bibliotek dostarczanych z aplikacją. Kod programu musi przejść przez parser, MIR i generator Rattle. Program ma obliczać wynik, pisać na stdout i kończyć proces odpowiednim kodem.

**Cel rozmiarowy** — po uruchomieniu portu rozwijaj profil `-Oz` zgodnie z sekcją 8. Docelowo Rattle ma pokonać C bez CRT w każdym z pięciu benchmarków.

**Baza analizy** — [anthropics/rattle, rewizja 3237c1496bb7566637d2bacf51c67d8c984d4e56](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56), 21 grudnia 2026. Ścieżki poniżej są względem katalogu `rattle/` w repozytorium. Analiza statyczna źródeł. Proponowane flagi, moduły Windows i przykłady odbioru wymagają implementacji. Nie wykonano bootstrapu ani testów portu.

### 1. Decyzje i granice

- Najpierw cross-kompilacja z Linux x86-64 lub zgodnego WSL2. Natywny `rattle.exe` jako narzędzie uruchamiane na Windows to osobny etap na końcu. Ograniczenie bez CRT dotyczy wytwarzanego programu. Bazel, AnTT i kompilator na hoście mogą korzystać ze swoich zwykłych zależności.
- Wykorzystaj istniejący format obiektów Rattle i assembler x86-64. Dodaj osobny linker PE i startup Win64. W ścieżce docelowej nie wywołuj GCC, MSVC, MinGW ani zewnętrznego linkera. Narzędzia LLVM i Microsoft są dopuszczalne do porównań i inspekcji.
- Bez CRT oznacza brak dynamicznego i statycznego dołączania CRT, kodu startowego CRT i ukrytych zależności od bibliotek kompilatora. Dozwolone są własne procedury Rattle i systemowe API Windows. W pierwszej wersji importuj wyłącznie jawnie wymienione funkcje z `KERNEL32.dll`. Zależności tranzytywne samego Windows nie stanowią importów aplikacji.
- Zacznij od `--unproved --baseline`, jednego wątku, typu wejścia `fn main() -> u8` i ograniczonego podzbioru `core`. Zachowaj domyślną kompilację Linux. Odrzuć pozostałe tryby dla Win64, dopóki nie przejdą własnych testów. Nie przenoś automatycznie linuksowych dowodów na Windows. Tryb nieweryfikowany nie gwarantuje bezpieczeństwa pamięci.
- Pierwsze wydanie nie obsługuje dowolnego FFI, wielowątkowości, linuksowego `std`, argumentów i środowiska procesu, wyjątków przechodzących przez ramki Rattle ani linkowania przyrostowego. Każde nieobsługiwane użycie musi zakończyć kompilację czytelnym błędem.

### 2. Mapa kodu i miejsca zmian

| Istniejący plik | Co sprawdziłem i jak to wykorzystać |
|---|---|
| `compiler/cli/src/arguments.rt` | Definicje kroków, opcji, walidacji i pomocy. Tu zacznij dodawanie wyboru platformy. |
| `compiler/cli/rattle/src/build.rt` | Około linii 142 krok build wywołuje `steps::link_inputs`. Sprawdź również sposób przekazywania konfiguracji do budowy obiektów. |
| `compiler/cli/src/steps.rt` | `link_inputs` około 205–230 obsługuje `--image`, sprawdza foreign crossings, wywołuje `stored::load_reached`, `codegen::link_program` i `disk::write_executable`. Wspólne miejsce dla build i link. |
| `compiler/backend/codegen/src/program.rt` | `link_program` → `link_calling` wylicza fills, rezerwę stosu oraz system calls. `unproved_runtime` dokłada trzy obiekty. To główny punkt rozdzielenia platform. |
| `compiler/backend/object/src/{item,contents,symbol,relocation}.rt` | Własny format obiektów, symbole, statyki, wskaźniki i relokacje. Nie jest to COFF. |
| `compiler/backend/link/src/{lib,layout,references,contents,elf,relink}.rt` | Obecny linker tworzy statyczny ELF PIE. Przejmij reguły rozwiązywania symboli, kontroli importów i zakresów. Układ pliku, znaczniki i politykę wskaźników zdefiniuj dla PE. |
| `compiler/backend/runtime/src/{lib,thread,launch,inputs,linux,pages}.rt` | Linux startuje bez libc. `thread::run_main` pokazuje stan rejestrów i kolejność inicjalizacji. `with_start` dodaje też procedury linuksowe, więc podmiana samego wejścia nie wystarczy. |
| `compiler/backend/codegen/baseline/src/prologue.rt` | `open_frame` około linii 87 zapisuje RBP poniżej RSP. Wariant Win64 wymaga zmiany już przy generowaniu obiektu. |
| `compiler/backend/abi/ffi/adapters/src/code.rt`, `abi/ffi/hosted/src/elf.rt` względem backendu | Istniejące adaptery zakładają m.in. red zone. Ścieżka hosted z libc i obrazem ELF nie jest ścieżką dla tego portu. |
| `compiler/backend/runtime/tests/src/main.rt`, `compiler/backend/build/tests/executables/copies/src/pointers.rt` | Wzorce budowania obiektów testowych, wywołania linkera i testowania wskaźników. |

### 3. Uruchomienie prac

Najpierw przeczytaj główny `AGENTS.md` oraz wskazane tam `skills/rattle/SKILL.md` i `skills/antt/SKILL.md`. Zachowaj lokalne zmiany użytkownika. Pracuj w osobnej gałęzi lub worktree. Zapisz SHA, wersje narzędzi, dostępne CPU, RAM i miejsce. Przy nowszym HEAD zweryfikuj powyższe symbole ponownie.

Na Linux x86-64 z AVX2 przygotuj Bash 4.4+, GNU coreutils 8.31+, gcc, rustup, Bazelisk jako bazel, sieć i katalog `x86-model` z repo. README podaje 4–6 h dla pierwszego bootstrapu na 12 rdzeniach z 32 GiB RAM. Zapewnij ponad 10 GB wolnego miejsca i zapas na cache. Najpierw szukaj istniejącego kompilatora.

```bash
# Z katalogu głównego repo
git rev-parse HEAD
cd rattle
if [ ! -x build/rattle ]; then
  (cd ../antt && rustup target add x86_64-unknown-linux-musl) || exit 1
  ./bootstrap.sh || exit 1
fi
bazel build --output_groups=code //library/{core,os,access,heap,global,alloc,std}
build/rattle build --unproved --crate-name bank --output build/bank \
  --library-crates core,os,access,heap,global,alloc,std \
  $(for c in core os access heap global alloc std; do echo "$c=bazel-bin/library/$c/$c.rti"; done) \
  bank=tests/first_programs/bank/src/main.rt,core,std
file build/bank
```

Zachowaj działający kompilator bazowy i wynik kontrolny Linux. README podaje `./bootstrap.sh build/rattle` do przebudowy z istniejącego kompilatora. Przed startem sprawdź reguły Bazel i manifesty bootstrapu dla nowych modułów. Prowadź log długich kompilacji. Podczas bootstrapu przygotuj testy formatu PE i runner Windows. Nie uznawaj samego zbudowania kompilatora za test targetu.

### 4. Kolejność implementacji

#### M0 — niezależny test loadera

W nowym module, np. `compiler/backend/pe/`, zbuduj testowy obraz wywołujący `ExitProcess(42)`. Użyj assemblera repo lub jawnego krótkiego bufora testowego. Uruchom na Windows x64. Ten test izoluje nagłówki, importy, IAT i wyrównanie stosu. Nie zalicza kompilacji Rattle. Nie wstawiaj kodu zwracającego stałą do produkcyjnej ścieżki linkowania.

#### M1 — prawdziwy program Rattle

1. Dodaj proponowaną opcję `--target x86_64-windows-nocrt` do build, object i link. Ustal domyślny Linux przy braku opcji. Rozdziel platformę uruchomienia kompilatora od platformy programu. Sprawdź przetwarzanie `#![targets(...)]`, konfigurację bibliotek, atrybuty i selekcję intrinsics. Nie zamieniaj globalnie tekstu `x86_64-linux`.
2. Przekaż target do generowania kodu i linkera. Rozdziel cache, wersje lub nagłówki obiektów wg targetu i ABI. Zbuduj dla Windows wymagane fragmenty core. Odrzuć mieszanie obiektów Linux i Win64, także przy ręcznym `link`. Dla pierwszego eksperymentu można ograniczyć interfejs do build i wyłączyć import obcych obiektów.
3. W `link_inputs` odrzuć dla Windows opcję `--image` przed przejściem do hosted. Zachowaj sprawdzanie obcych wywołań i ładowanie osiągalnych definicji. Dodaj np. `codegen::link_program_win64` obok obecnego `link_program` i zwróć `Rope` do istniejącego zapisu. Nie zmieniaj ścieżki `verdict`.
4. Odtwórz z `link_calling` deklarację main, `fills::holders`, `fills::unproved`, `tables::stack_reserve()` i wykrywanie usług runtime. Zamiast `Starter::Linux` utwórz oddzielny obiekt Win64. Dołącz `tables::object(limits)` i `byte_routines()` po audycie stosu oraz zależności. Te ostatnie dostarczają Copy, Fill, Compare i Remainder. Nie podłączaj całego `with_start`.
5. Ogranicz domknięcie zależności do obsłużonych definicji. Dla każdej wymaganej usługi zapisz nazwę, powód i implementację. Nieznany symbol, nieobsługiwany syscall, TLS lub konstrukcja ABI mają zatrzymać link z nazwą symbolu i odwołującej się funkcji. Nie generuj atrap zwracających sukces.
6. Zaimplementuj opisane dalej poprawki stosu i linker. Przetestuj trzy osobno kompilowane źródła zwracające 0, 42 i 255. Dodaj niestałe obliczenie z wywołaniem funkcji i rekurencją. Wymuś realne ramki i sprawdź disassembly.

Minimalny plik `exit42.rt` wzorowany na sygnaturze z `tests/config/in_main.rt` ma zawierać `fn main() -> u8 { 42 }`. Poniższe polecenie to **projekt interfejsu po zmianach**. Dopasuj przekazywanie biblioteki core do faktycznego układu artefaktów Win64 i dostarcz działający skrypt.

```bash
build/rattle build --unproved --baseline --target x86_64-windows-nocrt \
  --crate-name exit42 --output build/exit42.exe --library-crates core \
  core=build/win64/core/core.rti exit42=tests/win64/exit42.rt,core
```

#### M2 — stdout, dane i pamięć

Dodaj małą funkcję platformową `write_stdout` z ustalonym kontraktem adres, długość, liczba zapisanych bajtów lub błąd. Poprowadź ją przez kontrolowaną operację runtime rozpoznawaną przez frontend i backend. Prześledź istniejące `Runtime::SystemCall(ItemId)`, `runtime/src/calls.rt` i `system_calls::in_objects`. Nie wystawiaj ogólnego FFI tylko dla jednego wywołania. Jeśli tymczasowo mapujesz istniejące write, obsługuj wyłącznie znane deskryptory, odtwórz oczekiwany format wyniku i jawnie odrzucaj resztę.

- `GetStdHandle(STD_OUTPUT_HANDLE)` → sprawdzenie NULL i INVALID_HANDLE_VALUE → synchroniczne `WriteFile`. Piąty argument NULL umieść w slocie stosu. Zmienna DWORD z liczbą zapisanych bajtów musi mieć osobne miejsce poza shadow space i argumentami. Obsłuż krótkie zapisy, zero postępu, błędy i długości ponad DWORD. Testuj dokładne bajty ASCII z przekierowaniem do pliku.
- Gdy osiągalny kod wymaga stron, przeanalizuj dokładny kontrakt `pages.rt`. Dla zwykłych prywatnych stron użyj `VirtualAlloc(NULL, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE)` oraz `VirtualFree(base, 0, MEM_RELEASE)` dla całej rezerwacji. Śledź bazę, długość, wyrównanie i błędy. Zwolnienie fragmentu i remap wymagają odrębnej obsługi. Nie podstawiaj ślepo VirtualFree pod munmap. Funkcje nieosiągalne nie powinny powiększać importów.
- Przetestuj stały napis, modyfikowalną statykę, wyzerowany bufor, wskaźnik do wnętrza danych i wskaźnik funkcji. Program `hello.exe` powinien wypisać dokładnie `Rattle Win64\r\n` i zwrócić 0.

### 5. Stos, ABI i startup

**Największe ryzyko portu to kod już wygenerowany przed linkerem.** Windows traktuje obszar poniżej bieżącego RSP jako nietrwały. W `baseline/src/prologue.rt::open_frame` występuje zapis do `[rsp-8]` przed przesunięciem RSP. Podobny wzorzec występuje w `codegen/optimizing/lowering/src/shared/wrapper.rt` oraz adapterach FFI. Sam przełącznik formatu wyjściowego tego nie naprawi.

- Dla Win64 wydziel wariant prologu. Zarezerwuj slot przed zapisem, np. przez push RBP lub zmniejszenie RSP i zapis w zarezerwowane miejsce. Zachowaj pozycję RBP względem adresu powrotnego, układ argumentów, obliczanie głębokości, test przepełnienia i symetryczny epilog. Sprawdź ścieżki błędu i ogonowych wywołań. Nie zmieniaj wspólnego kodu pod istniejącym dowodem bez aktualizacji jego założeń.
- Zbadaj wszystkie odwołania względem RSP i pochodnych adresów, również w procedurach tabel i kopiowania. Odróżniaj samo obliczanie adresu przez LEA od dostępu do pamięci. Zestaw analizę źródeł z deasemblacją. Przed włączeniem dev i O3 powtórz audyt dla quick, optimizing i przejść do baseline.
- W MVP zachowaj stos głównego wątku Windows. Ustal jawne wartości PE StackReserve i StackCommit oraz mniejszy logiczny budżet Rattle. Zapewnij faktyczne pokrycie budżetu przez skomitowane strony z marginesem na start, wywołania API i awaryjne zakończenie. Sprawdź granice przy wejściu, np. przez `GetCurrentThreadStackLimits` i weryfikację skomitowanego zakresu przez `VirtualQuery`. Nie utożsamiaj końca rezerwacji z końcem skomitowanych stron. Przy wzroście stosu stosuj sondowanie kolejnych stron przed dużą zmianą RSP. Nie importuj CRT `__chkstk`. Nie przełączaj RSP na zwykły bufor z VirtualAlloc.
- Odtwórz semantykę `runtime/src/thread.rt::record_settings` i `run_main`. Ustaw `Runtime::Settings`, uwzględnij offset `slots::END`, wyrównanie i miejsce na tabele. Przed wywołaniem main przygotuj RBX jako dolną podstawę używaną przez runtime, R15 jako tę podstawę plus rezerwa, RBP i R14 zgodnie ze ścieżką głównego wątku początkowo zero. Uruchom `fills.make_tables` po przygotowaniu danych. Sprawdź cały stan w debuggerze. Odrzuć TLS aż do implementacji jego semantyki. Nie odczytuj argc, envp, auxv ze stosu Windows. Pomiń vDSO, SIGPIPE i linuksowe syscalle.
- Wywołaj prawdziwy symbol main przez konwencję Rattle, z wyrównaniem opisanym w `thread.rt`. Wynik u8 wyzeruj do 32 bitów instrukcją `movzx ecx, al` i wywołaj `ExitProcess`. Osobne ścieżki panic i overflow mają dawać udokumentowane różne kody oraz działać przy ograniczonym stosie.
- Rattle może zachować własną wewnętrzną konwencję. Na każdej granicy WinAPI umieść adapter. Dla argumentów całkowitych i wskaźników użyj RCX, RDX, R8, R9. Przed CALL wyrównaj RSP do 16 i zapewnij 32 bajty shadow space. Piąty argument leży w `[rsp+32]` przed CALL. Zapisz wartości żywe po obu stronach, uwzględnij rejestry nieulotne Win64, w tym RDI, RSI i XMM6–15. Nie zakładaj, że wszystkie funkcje Rattle mają układ argumentów jak linuksowe wrappery syscall.
- Dla ramek non-leaf generuj zgodne prologi i epilogi oraz uporządkowane `.pdata` i `.xdata` z katalogiem Exception. Dane wyprowadź z faktycznie wyemitowanych instrukcji. Sprawdź również wewnętrzne ramki Rattle. Jeśli nie da się opisać konkretnej ramki, ogranicz obsługiwany podzbiór i zgłoś błąd. Prototyp bez pełnego unwind oznacz jako eksperymentalny. Nie deklaruj obsługi SEH.

Przykład tylko dla osobnego testu M0, przy wejściu z RSP modulo 16 równym 8. Po powrocie z main wyrównanie może być inne. Nie kopiuj stałej 40 bez sprawdzenia.

```asm
sub rsp, 40
mov ecx, 42
call qword ptr [rip + disp32_to_ExitProcess_IAT]
int3
```

### 6. Linker PE32+ bez pośredniego COFF

1. Zbuduj indeks deklaracji i definicji. Wykryj duplikaty, kolizje, nieaktualne interfejsy i brak `Runtime::Start`. Zachowaj weryfikację także dla obiektów dodanych przez runtime. Przygotuj mapę symbol → sekcja, offset, rozmiar, wyrównanie, RVA. Ustal deterministyczną kolejność.
2. Grupuj `Contents::Code` w RX `.text`, `Constant` w R `.rdata`, `Variable` w RW `.data`. `Zeroed` i `Cache` umieść w wyzerowanym obszarze wirtualnym, z zachowaniem wymagań ciągłości cache. Rozdziel wirtualny rozmiar od bajtów na dysku. Oddziel IAT od kodu. Nie używaj RWX.
3. Zarezerwuj nagłówki MZ, e_lfanew, podpis PE z dwoma zerami, COFF AMD64 0x8664 i Optional Header PE32+ 0x20B. Przyjmij początkowo ImageBase 0x140000000, SectionAlignment 4096, FileAlignment 512, subsystem CUI 3, 16 katalogów. Oblicz SizeOfHeaders, SizeOfImage, rozmiary sekcji i AddressOfEntryPoint jako RVA startupu. Ustaw NX_COMPAT i DYNAMIC_BASE, zapewnij prawidłowe relokacje. Zapisuj little-endian z kontrolą przepełnień. Dla deterministyczności ustaw timestamp na zero.
4. Najpierw wymierz sekcje i ustal RVA, następnie wypełniaj odwołania. Dla kodu użyj `object/src/relocation.rt::Relocation::apply` z bazą początku fragmentu kodu i adresem celu w tej samej przestrzeni RVA. Sprawdź wcześniej zakres pola, rozmiar i zasięg. `Address` obejmuje 7 bajtów, `Near` 4. Uwzględnij pola NearOrStub, AddressOrStub, FarLow/High oraz WordLow/High. Nie traktuj ich wszystkich jak REL32. W MVP ogranicz rozpiętość obrazu do poniżej 2 GiB i odrzucaj przypadki wymagające niezaimplementowanych stubów.
5. Oddziel relokacje kodu od `Data::pointers()`. Dla każdego absolutnego wskaźnika statycznego zapisz preferowane VA celu plus addend i dodaj DIR64 typu 10 dla **miejsca zapisu**. Grupuj wpisy według strony 4 KiB, wyrównaj bloki do 4 bajtów wpisem ABSOLUTE, ustaw katalog Base Relocation. Nie uruchamiaj dla tych samych pól linuksowego `fill_in_pointers`. Adresy RIP-relative i pola RVA nie dostają DIR64. Do testu ASLR użyj obrazu z rzeczywistym wskaźnikiem absolutnym, np. tabelą adresów startowych. Nie twórz fałszywych wpisów.
6. Przejrzyj wszystkie `Marker` z `object/src/symbol.rt`. Zdefiniuj LoadAddress jako bazę obrazu. Usunięcie linuksowej listy PointersStart/End wymaga usunięcia jej konsumentów. Dla nieobsługiwanych odwołań do markerów locals zgłoś konkretny błąd.
7. Dla każdej DLL utwórz deskryptor importu, ciąg nazwy, ILT i IAT z 64-bitowymi wpisami zakończonymi zerem, Hint/Name wyrównane do 2 oraz końcowy pusty deskryptor. Wypełnij katalogi Import i IAT. Dla `call [rip+disp32]` licz różnicę do slotu IAT od końca instrukcji. Możesz zastosować lokalny thunk `jmp [rip+disp32]` jako cel zwykłego wywołania Rattle po adapterze. Nie myl adresu slotu z adresem funkcji.
8. Wypisz mapę linkera z pochodzeniem każdego fragmentu i listą importów. Nie generuj importów opóźnionych, automatycznego ładowania DLL ani niejawnego dołączania bibliotek. Zapisuj EXE dopiero po walidacji obrazu.

### 7. Odbiór i dowody działania

Na hoście sprawdź strukturę każdego EXE. Poniżej przykładowe narzędzia diagnostyczne.

```bash
llvm-readobj --file-headers --sections --coff-imports --coff-basereloc --unwind build/exit42.exe
llvm-objdump -d --x86-asm-syntax=intel build/exit42.exe
```

Na czystym Windows 10/11 x64 wykonaj minimum ten test w katalogu z artefaktami. W CI dodaj limit czasu dla każdego procesu.

```powershell
$ErrorActionPreference = 'Stop'
foreach ($expected in @(0, 42, 255)) {
    $exe = (Resolve-Path "./exit$expected.exe").Path
    $p = Start-Process -FilePath $exe -PassThru -NoNewWindow
    if (-not $p.WaitForExit(10000)) { $p.Kill(); throw "Timeout $exe" }
    if ($p.ExitCode -ne $expected) { throw "$exe returned $($p.ExitCode)" }
}
$hello = (Resolve-Path './hello.exe').Path
$out = Join-Path $PWD.Path 'stdout.bin'
$info = [Diagnostics.ProcessStartInfo]::new()
$info.FileName = $hello
$info.UseShellExecute = $false
$info.RedirectStandardOutput = $true
$p = [Diagnostics.Process]::Start($info)
$buffer = [IO.MemoryStream]::new()
$copy = $p.StandardOutput.BaseStream.CopyToAsync($buffer)
if (-not $p.WaitForExit(10000)) { $p.Kill(); throw 'Timeout hello' }
if (-not $copy.Wait(5000)) { throw 'Timeout stdout' }
[IO.File]::WriteAllBytes($out, $buffer.ToArray())
$got = [BitConverter]::ToString($buffer.ToArray())
if ($p.ExitCode -ne 0 -or $got -ne '52-61-74-74-6C-65-20-57-69-6E-36-34-0D-0A') {
    throw "hello failed, bytes $got"
}
```

| Test | Kryterium zaliczenia |
|---|---|
| Pochodzenie kodu | Zapisz źródła, hash obiektów i mapę. Zmiana algorytmu zmienia kod funkcji main lub jej wywołań oraz wynik zgodnie z oczekiwaniem. |
| Brak CRT | Automatyczna lista dozwolonych DLL i funkcji, również kontrola delay imports. Odrzuć m.in. msvcrt, ucrtbase, api-ms-win-crt-*, vcruntime*, msvcp*, libgcc i libwinpthread. Sprawdź też pochodzenie wszystkich sekcji i historię poleceń, bo sama tabela importów nie wykrywa statycznej CRT. |
| ABI | Wywołania z 0–6 argumentami, kontrola wyrównania, wartowników w rejestrach i na stosie, zapisu przez piąty argument testowego adaptera. Sprawdź stos w debuggerze podczas wywołania WinAPI. |
| Stos | Rekurencja, ramka większa niż strona z użyciem wszystkich stron, kontrolowane przepełnienie, brak zapisu pod niezarezerwowany RSP. Test odtworzenia stosu przez debugger lub RtlVirtualUnwind. |
| Relokacje | Symuluj loader dla dwóch baz i sprawdź każdy wskaźnik. Na Windows potwierdź co najmniej jedno załadowanie poza preferowaną bazą. Sama wielokrotna próba uruchomienia nie dowodzi zmiany bazy. |
| Błędy | Zepsuty obiekt, nieznany import, obiekt Linux w Win64, TLS, nieobsługiwany syscall, próba verdict lub hosted kończą się błędem bez nowego EXE. |
| Regresja | Dotychczasowy Linux ELF, testy linkera i runtime przechodzą. Dwa identyczne buildy Windows dają ten sam SHA-256. |
| Rozmiar | Podaj bajty EXE, rozmiar kodu, nagłówków, danych i importów. Zmierz przed optymalizacją i po niej. Nie usuwaj zabezpieczeń dla uzyskania mniejszego pliku. |

Wine może dać szybki test pomocniczy. Odbiór wymaga wykonania na prawdziwym Windows lub w maszynie wirtualnej z Windows. Przy braku takiej maszyny dostarcz runner, logi testów wykonanych lokalnie i oznacz status Windows jako niezweryfikowany.

### 8. Profil `-Oz` i rywalizacja z C bez CRT

**Cel końcowy projektu** — wygenerować mniejszy samodzielny EXE niż najlepszy zmierzony odpowiednik w natywnym C bez CRT w każdym z pięciu testów. Najważniejszym sprawdzianem praktycznym jest grywalna gra 3D. Raportuj wynik każdego testu osobno. Zwycięstwo w jednym programie nie przesądza o wyniku całego zestawu.

#### 8.1. Budżety i kryteria funkcjonalne

Przyjmij 1 KiB = 1024 bajty. Budżety są celami projektowymi. W obu językach zaimplementuj ten sam scenariusz i użyj wspólnych danych testowych.

| ID | Program | Budżet EXE | Co musi działać |
|---|---|---:|---|
| B01 | Return 42 | 4 KiB · 4096 B | Prawdziwy main zwraca 42. Runner sprawdza kod procesu oraz warianty 0 i 255. Mierz wariant 42. |
| B02 | Hello World | 6 KiB · 6144 B | Dokładnie 14 bajtów `Rattle Win64\r\n`, przekierowanie stdout, identyczna obsługa błędu zapisu i kod sukcesu 0. |
| B03 | Okno WinAPI | 10 KiB · 10 240 B | Widoczne okno z obszarem klienta 800 × 600, obsługa komunikatów, przerysowanie, zamknięcie przez Esc i przycisk X. |
| B04 | Obracający się sześcian OpenGL | 16 KiB · 16 384 B | Okno jak B03, kontekst WGL, perspektywa, bufor głębokości, sześć kolorowych ścian, obrót w dwóch osiach, wymiana buforów. |
| B05 | Grywalna proceduralna gra 3D | 64 KiB · 65 536 B | Labirynt 3D generowany z ziarna, ruch i obrót kamery, kolizje, pięć znajdziek, wyjście po zebraniu kompletu, ekran zwycięstwa i restart. Bez zewnętrznych zasobów. |

Dla B04 i B05 uzgodnij ten sam profil OpenGL, rozdzielczość, ścieżkę renderowania i jakość obrazu. Przed optymalizacją zamroź specyfikację testów, ziarna, algorytm generatora, krok symulacji i sekwencje wejścia. Porównaj stan gry po odtworzeniu przejścia oraz obrazy w ustalonych klatkach na jednej maszynie. Ustal tolerancję różnic rasteryzacji z góry. Obie wersje muszą pozostać interaktywne. Automatyzację pomiarową trzymaj poza EXE, bez przenoszenia do niej logiki programu. Powtórz test użytkowy na dokładnie tych plikach, których rozmiar raportujesz.

#### 8.2. Jak wdrożyć profil

1. **Po M2** dodaj `-Oz` w `compiler/cli/src/arguments.rt` obok `--baseline` i `-O3`. W trybie Win64 obsłuż build i object. Wykryj sprzeczne flagi. Przekaż profil do codegenu, kluczy cache i linkera, także dla osobnego kroku link. Zapisuj profil w metadanych obiektów. Odrzuć niezgodne kombinacje. Dla Windows zachowaj wymóg `--unproved`.
2. **Najpierw linker.** Uruchom B01 i B02 na sprawdzonym generatorze baseline. Po dodaniu runtime ponownie wyznacz osiągalność od startupu, main, callbacków, wymaganych tablic i pośrednich odwołań. Uwzględnij relokacje kodu, wskaźniki danych oraz zależności inicjalizatorów. Usuwaj nieosiągalne procedury, przepisy tablic, adaptery, importy i ich metadane unwind. Sprawdź, czy prosty program nadal wciąga całe `tables::object(limits)` lub `byte_routines()`.
3. **Połącz bezpieczne duplikaty.** Porównuj kod i stałe wraz z celami relokacji, addendami, wyrównaniem i wymaganiami ABI. Zachowaj odrębne adresy, jeżeli program może rozróżnić obiekty albo funkcje. Nie scalaj danych modyfikowalnych. Testuj porównania wskaźników oraz wywołania przez tablice.
4. **Optymalizuj koszt w bajtach.** Porównaj współdzielenie kodu generycznego z kosztem procedur budujących tabele. Specjalizuj, gdy pozwala to usunąć większą część runtime. Ogranicz rozwijanie pętli i inlining zwiększający kod. Preferuj krótsze instrukcje, krótkie skoki po ustaleniu układu i współdzielenie powtarzalnych sekwencji, gdy zysk przewyższa koszt wywołań, ramek i unwind. Po audycie Win64 porównaj warianty quick i optimizing na tych samych wejściach.
5. **Zmierz narzut PE.** Minimalizuj padding przy zachowaniu wymaganych wyrównań. Grupuj małe bloki o zgodnych prawach dostępu i cyklu życia. Przenieś dane zerowane do obszaru wirtualnego. Usuń niepotrzebne napisy diagnostyczne, zachowując wymagane zachowanie błędów. Mapę symboli zapisuj obok EXE. Nie usuwaj kontroli pamięci, stosu, wymaganych danych unwind, ASLR, NX ani relokacji potrzebnych loaderowi.
6. **Po każdym kroku** przebuduj dostępne benchmarki z daną optymalizacją i bez niej. Porównaj surowy kod, dane i finalny rozmiar pliku. Zysk 100 B w kodzie może dać 0 B na dysku z powodu wyrównania sekcji. Dodaj testy regresji wyniku, rozmiaru i poprawności. Zabroń wykrywania nazw benchmarków i wstawiania gotowych wyników przez kompilator.

Docelowy interfejs po implementacji profilu, z tym samym źródłem co w M1:

```bash
build/rattle build --unproved -Oz --target x86_64-windows-nocrt \
  --crate-name exit42 --output build/exit42-oz.exe --library-crates core \
  core=build/win64/oz/core/core.rti exit42=tests/win64/exit42.rt,core
```

B03–B05 włączaj wraz z obsługą GUI, callbacków i WGL. Rozszerzaj listę dopuszczonych DLL osobno dla każdego testu o potrzebne USER32, GDI32 i OPENGL32. Zachowaj ograniczenia konsolowych B01 i B02.

#### 8.3. Uczciwy punkt odniesienia i wynik

- Przygotuj ręcznie zoptymalizowane odpowiedniki C z własnym wejściem, bez CRT i bibliotek domyślnych. Porównaj co najmniej Clang/LLD z `-Oz` i MSVC/LINK z `/O1` na Win64. Sprawdź warianty z LTO, usuwaniem martwych sekcji i bezpiecznym scalaniem kodu. Zachowaj najmniejszy poprawny wynik C osobno dla każdego programu. Gdy któregoś zestawu narzędzi brakuje, oznacz porównanie jako częściowe.
- Stosuj równoważne wymagania ABI, zabezpieczeń, metadanych unwind i zachowania w błędach. Te same funkcje systemowe mogą być dostępne obu implementacjom. Bez packerów, kompresji EXE, zewnętrznych danych, dodatkowych DLL użytkownika i kodu pobieranego z sieci. Porównuj gotowe niepodpisane obrazy release bez symboli debugowania. Zweryfikuj brak CRT po obu stronach zgodnie z sekcją 7.
- Wcześniejsze próbki GCC bez CRT miały 2560 B dla Return 42 i 3072 B dla Hello World. Nie uruchomiono ich na Windows i nie miały pełnych metadanych unwind. Traktuj je jedynie jako orientację. Zbuduj i zweryfikuj od nowa właściwą bazę C.
- Mierz długość całego pliku w bajtach, np. `(Get-Item -LiteralPath $exe).Length`. Nie używaj rozmiaru na woluminie, SizeOfImage ani wielkości archiwum. Wykonaj dwa czyste buildy każdego wariantu i sprawdź powtarzalność.
- Dla każdego testu zapisz `C_min` jako najmniejszy poprawny EXE w C i `R_Oz` jako wynik Rattle. Oszczędność wynosi `C_min - R_Oz` bajtów oraz `100 × (C_min - R_Oz) / C_min` procent. **Wygrana wymaga R_Oz < C_min.** Remis raportuj oddzielnie. Niezależnie oznacz spełnienie budżetu. Przykładowo 4096 B wobec 3072 B mieści się w budżecie B01 i przegrywa z C.
- Raportuj liczbę wygranych, remisów i przegranych oraz brakujące pomiary. Cel pełny to 5/5 ścisłych zwycięstw. Jeśli wynik ogranicza minimalny układ PE, pokaż koszt nagłówków, wyrównania i sekcji oraz najmniejszą zmianę potrzebną do zejścia o kolejny blok. Nie ogłaszaj ogólnej przewagi na podstawie sumy rozmiarów.

Dostarcz `bench/size/` ze źródłami C i Rattle, skryptami budowania, runnerem oraz plikami `SIZE_REPORT.md` i `sizes.csv`. Zapisz wersje narzędzi, flagi, hashe, wyniki walidacji, rozmiary baseline, -Oz i wszystkich wariantów C, różnice, budżety i wynik pojedynku. Dołącz rozbicie na funkcje, runtime, dane, importy, unwind, relokacje, nagłówki i padding bez podwójnego liczenia. Przy każdej przegranej wskaż największe źródło nadmiaru i następny eksperyment.

### 9. Co przekazać po zakończeniu

- Zmiany w repo wraz z regułami budowania, przykładami, testami negatywnymi i jednym skryptem odtwarzającym build z czystego checkoutu. Oddziel commity dotyczące CLI, ABI, PE, runtime i testów.
- Artefakty `exit0.exe`, `exit42.exe`, `exit255.exe`, `hello.exe`, test obliczeniowy oraz test relokacji. Do każdego źródło, mapa symboli, rozmiar, SHA-256 i wynik uruchomienia.
- Raport `WIN64_STATUS.md` z SHA bazowym i końcowym, wersją systemu, listą obsługiwanych funkcji, dokładnymi poleceniami, importami, wynikami i znanymi ograniczeniami. Wyraźnie oddziel test loadera od wykonania programu Rattle i weryfikację testową od dowodów formalnych.

### 10. Dalsze etapy po uzyskaniu działającego EXE

1. **Małe gry** — dodaj subsystem GUI, importy USER32 i GDI32, adapter wywołania zwrotnego Win64 → Rattle dla WndProc, obsługę komunikatów, zegar QueryPerformanceCounter i bufor pikseli przez StretchDIBits. Testem będzie jedno okno z animacją i wejściem klawiatury, z raportem rozmiaru. Nie dodawaj tego do importów programów konsolowych.
2. **Wydajność** — włącz dev, potem O3, osobno mierząc rozmiar i wydajność. Kontroluj każdą ścieżkę fallback do baseline. Rozszerzaj bibliotekę platformową o pliki UTF-16, czas, argumenty, stertę, TLS i wątki zgodnie z kontraktami.
3. **Kompilator działający natywnie na Windows** — zinwentaryzuj zależności hosta od Unix w CLI, systemie plików, puli wątków, mapowaniu pamięci i narzędziach bootstrapu. Przenieś biblioteki wymagane przez sam kompilator, skompiluj go krzyżowo, a następnie zbuduj nim ten sam zestaw próbek na Windows. Osobno zbadaj samokompilację i odtwarzalność.
4. **Weryfikacja formalna** — osobny projekt obejmujący model ładowania PE, granice WinAPI, stos, nowe relokacje i dowód zachowania programu. Nie zastępuj brakujących dowodów bezwarunkowymi aksjomatami.

### Źródła techniczne

- [Kod Rattle w analizowanej rewizji](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle) oraz [opis backendu](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/compiler/backend/README.md)
- [Linkowanie programu](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/compiler/backend/codegen/src/program.rt) i [startup wątku](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/compiler/backend/runtime/src/thread.rt)
- Microsoft Learn — [PE Format](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format), [x64 calling convention](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention?view=msvc-170), [x64 stack usage](https://learn.microsoft.com/en-us/cpp/build/stack-usage?view=msvc-170), [x64 exception handling](https://learn.microsoft.com/en-us/cpp/build/exception-handling-x64?view=msvc-170)
