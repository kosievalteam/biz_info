# 중소기업 지원사업 정보조회 (웹)

중소벤처기업연구원(KOSI) 정책평가팀 · 내부 조회용

**로그인한 사람만** 볼 수 있습니다. 이 저장소에는 화면 파일만 있고 자료는 들어 있지 않습니다 —
사업·공고 자료는 Supabase 에 있고, 로그인하지 않으면 한 줄도 읽히지 않습니다(RLS).

## 조회할 수 있는 것

| 탭 | 내용 |
|---|---|
| 세부사업 | 중앙부처·지자체 세부사업 (2023~2026년) |
| 내역사업 | 내역사업 단위 |
| 공고정보 | 기업마당 공고 |
| 전부처 재정사업 | 중소기업 지원사업 밖의 중앙부처 재정사업 |

예산서 원문(📄)은 중앙부처 **2024~2026년**만 제공합니다.

## 파일

| 파일 | 내용 |
|---|---|
| `index.html` | 화면 전부 (외부 라이브러리를 쓰지 않습니다) |
| `config.js` | Supabase 주소와 publishable 키 — **공개되어도 되는 값**입니다 |

`config.js` 의 키는 브라우저에 실려야 동작하는 공개용 키입니다. 접근 통제는 서버 쪽 RLS 정책이 합니다.

## 사업돋보기 도우미 (챗봇)

두 가지 판이 있습니다. **지금 쓰는 것은 ① claude.ai 판**입니다.

### ① claude.ai 판 — 구독 사용량으로 (관리자 몇 명용, API 키 없음)

- 페이지: claude.ai 아티팩트 「사업돋보기 도우미」 (원본 `artifact/biz-assistant.html`)
- 답은 **보는 사람의 claude.ai 구독 사용량**으로 만들고, 자료는 보는 사람이 claude.ai 에 연결한
  **Supabase 커넥터의 `execute_sql`** 로 조회합니다.
- 조회는 언제나 `begin transaction read only; set local role authenticated; …; rollback;` 으로 감싸서
  실행합니다 → 사이트 로그인 사용자와 같은 권한(RLS)·읽기 전용. 쓰기·여러 문장은 페이지와 DB 양쪽에서 막힙니다.
- 쓰는 사람마다 필요한 것: claude.ai 로그인, 설정 → 커넥터에서 **Supabase 연결**(이 프로젝트에 접근할 수 있는 계정).
  처음 질문할 때 Claude 사용·커넥터 사용 허락을 한 번 묻습니다.
- 페이지를 고치면 claude.ai 에 다시 올려야 합니다(이 저장소 파일만 고쳐서는 바뀌지 않습니다).

### ② 사이트 판 — API 키로 (팀 전체용, 지금은 꺼 둠)

`config.js` 에 `chat: true` 를 넣으면 조회 화면 오른쪽 아래에 **도우미에게 묻기** 단추가 나타납니다
(기본 `chat: false` — 단추 숨김). 질문하면 Claude 가 DB 를 직접 조회해 답하고,
답 아래 "조회한 자료 보기"에 실제로 실행한 SQL 이 나옵니다.

| 구성 | 위치 | 하는 일 |
|---|---|---|
| 대화창 | `index.html` (`사업돋보기 도우미` 부분) | 질문을 보내고, 진행 상황과 답(표·목록)을 그립니다 |
| Edge Function `biz-chat` | `supabase/functions/biz-chat/index.ts` | 로그인 확인 → 하루 한도(`chat_take`, 1인 50회) → Claude 가 `run_sql` 도구로 조회 → `chat_log_add` 로 기록 |
| `chat_sql()` | `supabase/chat_sql.sql` | **로그인한 사용자 권한(RLS 그대로)** 으로 SELECT 문 하나만 실행, 최대 200행 |

- 모델: `claude-opus-5-5` (effort `medium`), 거절 시 서버 쪽 대체 모델(`fallbacks: "default"`).
- 질문·답·실행한 SQL 은 `chat_log` 에 남습니다(사용자는 읽을 수 없고 관리자만 SQL Editor 로 봅니다).
- 쓰기·여러 문장·비공개 테이블(`data_lock_*`, `auth.users` 등)은 DB 단에서 막힙니다.

**켜려면** — Supabase → Edge Functions → Secrets 에 `ANTHROPIC_API_KEY` 를 넣고, `config.js` 의 `chat` 을 `true` 로 바꿉니다.
키를 넣기 전에는 도우미가 "챗봇이 아직 설정되지 않았습니다" 라고 답합니다.

다시 배포할 때:

```bash
supabase functions deploy biz-chat --no-verify-jwt
```

(`--no-verify-jwt` 는 함수 안에서 `/auth/v1/user` 로 토큰을 직접 확인하기 때문입니다.)

## 고칠 때

이 폴더를 직접 고치지 마십시오. 원본은 `웹앱\` 이고, `python deploy_webapp.py` 가 여기로 복사해 올립니다.
