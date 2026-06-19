# 포트킬러 (PortKiller)

IDE(IntelliJ·VSCode)에서 서버를 띄우고 깜빡 잊은 채 IDE만 끄면, 서버 프로세스가 계속 포트를 물고 있어 다시 실행할 때 포트 충돌이 납니다. 포트킬러는 **명령어 없이** 그 프로세스를 찾아 클릭 한 번으로 종료하는 macOS 앱입니다.

- **메뉴막대(제어센터 옆)**: 아이콘 클릭 → 검색 → 종료 버튼. 빠른 정리.
- **본체 윈도우**: 표 형태로 포트·프로세스·PID·사용자·전체 명령어를 필터링하며 조회, 다중 선택 종료.

## 빌드 / 실행

```bash
./build.sh            # build/PortKiller.app 생성 (ad-hoc 서명, 비샌드박스)
open build/PortKiller.app

./build.sh install    # 빌드 후 /Applications 로 설치
```

- 요구: macOS 14+ (개발 환경은 26.4 / Apple Silicon에서 검증), Swift 툴체인(`swift build`). SwiftPM이 `devxoul/Then`을 자동으로 받습니다(최초 빌드 시 네트워크 필요).
- Apple 개발자 계정 불필요(ad-hoc). 처음 실행 시 Gatekeeper 경고가 나오면 우클릭 → 열기.

## 기능

| | 메뉴막대 | 윈도우 |
|---|---|---|
| 조회 | 검색(포트/이름/PID/사용자) | 검색 + 정렬된 표 |
| 필터 | 내 프로세스만 | 내 프로세스만 / 자동 새로고침 |
| 종료 | SIGTERM · SIGKILL 버튼 | 단일·다중 선택 종료, 더블클릭 |
| 안전장치 | 시스템 프로세스는 확인창 | 모든 종료에 확인창 |

- **자동 갱신**: 메뉴막대 4초, 윈도우 5초(끌 수 있음). 마지막 갱신 시각 표시.
- **시스템 보호**: ControlCenter·rapportd 등 `/System/Library`·`/usr/libexec` 데몬에 🔒 표시 + 종료 전 확인.
- **권한 폴백**: 다른 사용자/루트 소유 프로세스는 `EPERM` 시 관리자 암호 프롬프트(osascript)로 종료.
- **로그인 시 자동 실행**: `SMAppService`(설치된 `/Applications` 버전에서 가장 안정적).

## 동작 원리 / 설계 메모

- **포트 스캔**: `lsof -nP -w -iTCP -sTCP:LISTEN -F pcLtPn`(머신리더블) 파싱 → `ps -ww -o pid=,args=`로 전체 명령줄 보강. (pid, port)로 중복 제거(IPv4/IPv6 동시 리스닝 병합).
- **실행 위치 식별**: `lsof -a -d cwd -p <pids> -Fpn`로 각 프로세스의 작업 디렉터리(cwd)를 가져와 "작업 폴더" 컬럼/메뉴막대 부제목에 표시. IDE에서 띄운 서버는 cwd가 프로젝트 루트라 `java` 같은 이름만으로 구분 안 되는 프로세스를 폴더로 식별(검색도 가능). 홈은 `~`로 축약.
- **종료**: `Darwin.kill()` 시스템콜. `r==0`/`ESRCH`는 성공, `EPERM`은 관리자 폴백. 관리자 폴백은 **메인 스레드 밖**(`Task.detached`)에서 osascript를 돌려 UI 프리징을 막고, osascript **종료 코드**로 성공을 판정(취소/암호오류를 거짓 성공으로 처리하지 않음).
- **낙관적 제거 + 검증**: 종료 직후 행을 즉시 숨기되, 다음 스캔에서 `kill(pid,0)`로 실제 사망을 확인 — 죽은 잔상은 깜빡임 없이 숨기고, SIGTERM을 무시한 프로세스는 다시 표시.
- **비샌드박스**: 다른 프로세스 조회/종료가 필요하므로 샌드박스 미적용. 빈 엔타이틀먼트 ad-hoc 서명.

## 구조

```
Package.swift           SwiftPM (executable, dep: devxoul/Then)
Sources/
  PortKillerApp.swift   @main · Window + MenuBarExtra 씬 · LoginItem(SMAppService)
  PortProcess.swift     모델 + 검색/필터 + 위치(프로젝트/cwd) 계산
  Scanning.swift        Shell(워치독) · PortScanner(async·캐시) · SystemProtection · ProjectResolver
  PortMonitor.swift     @Observable 상태 · 비동기 refresh · kill/관리자 폴백
  Components.swift      LocationLabel · MenuPortRow · ProcessTable · ProcessStatusBar
  MenuBarView.swift     메뉴막대 팝오버 (검색·목록·종료·NSAlert 확인)
  MainWindowView.swift  본체 (Table·검색·다중선택·확인창)
Resources/Info.plist    번들 메타 (Dock+메뉴막대 동시, 비샌드박스)
Resources/AppIcon.icns  앱 아이콘 (Info.plist 의 CFBundleIconFile=AppIcon)
Tools/makeicon.swift    아이콘 생성기 (CoreGraphics 로 1024px → sips/iconutil 로 .icns)
build.sh                swift build → .app 조립(아이콘 포함) → ad-hoc 서명/설치
```

아이콘 다시 만들기: `swift Tools/makeicon.swift` → `Resources/icon_1024.png` 생성 후
`sips`/`iconutil` 로 `Resources/AppIcon.icns` 갱신(주황→빨강 스퀘어클 + 흰 디스크 번개 컷아웃).

성능: pid별 보강 캐시로 정상 새로고침은 `lsof` 1회만(ps·cwd·프로젝트 해석은 새 pid에만), idle CPU ~0%. 멈춘 마운트 대비 `Shell.run`에 워치독 타임아웃. pid 재사용 시 `command` 불일치로 캐시 무효화.
