# 핫플레이스 레이더 기획

하남·남양주·포천 인플루언서들이 소개하는 핫한 장소·맛집·아이 동반 장소·팝업 일정 정보를 한눈에 볼 수 있는 화면 기획 문서.

> UI는 나중에 피그마 디자인으로 교체 예정. 먼저 기능·데이터 구조를 잡고, 피그마 연결 후 디자인대로 수정한다.

## 핵심 아이디어

- 여러 인플루언서가 공통으로 소개하는 장소·행사를 겹침 많은 순으로 먼저 보여준다.
- 1명만 소개한 곳은 신뢰도가 낮아 기본 숨김, 토글로 켜서 볼 수 있다.
- 겹침이 많아도 광고 캠페인일 수 있어 광고 의심 표시를 붙인다.
- 마감일이 지난 게시물·혜택은 숨기거나 종료 표시한다.
- 온보딩 프로필로 맞춤 추천 순서를 매긴다.

## 인플루언서 리스트 (26명, 조회 2027-01-01)

### 하남 (6)

| 계정 | 팔로워 | 주제 |
|---|---:|---|
| [@hanammisa.eats](https://www.instagram.com/hanammisa.eats/) | 53,574 | 하남·미사 맛집 리뷰 |
| [@hanam_holic](https://www.instagram.com/hanam_holic/) | 48,011 | 하남 맛집·카페·놀거리 |
| [@mukbears](https://www.instagram.com/mukbears/) | 19,043 | 서울·하남 맛집, 신상 팝업 아카이브 |
| [@hanip.hanam](https://www.instagram.com/hanip.hanam/) | 13,085 | 하남 맛집 (직접 가본 곳) |
| [@meokit_hanam](https://www.instagram.com/meokit_hanam/) | 2,977 | 하남·서울경기 맛집, 여행 |
| [@hanam.misa.zip](https://www.instagram.com/hanam.misa.zip/) | 908 | 하남·미사 맛집·카페·데이트·핫플 모음 |

### 남양주 (7)

| 계정 | 팔로워 | 주제 |
|---|---:|---|
| [@namyangju._.people](https://www.instagram.com/namyangju._.people/) | 81,255 | 남양주 맛집·데이트·문화 정보 |
| [@gurinamyangju.eats](https://www.instagram.com/gurinamyangju.eats/) | 80,395 | 남양주·구리 맛집 리뷰 |
| [@namyangju_nadri](https://www.instagram.com/namyangju_nadri/) | 78,272 | 남양주·구리 데이트코스·문화 정보 |
| [@namyangju_holic](https://www.instagram.com/namyangju_holic/) | 65,386 | 남양주·구리 맛집·카페·놀거리 |
| [@all.about.namyangju.guri.hanam](https://www.instagram.com/all.about.namyangju.guri.hanam/) | 63,802 | 남양주·구리·하남 맛집·신상·핫플 |
| [@gurihotple](https://www.instagram.com/gurihotple/) | 43,791 | 구리·남양주 식당·카페·근교여행 |
| [@muk_namyangju](https://www.instagram.com/muk_namyangju/) | 1,486 | 남양주 근교 맛집·카페·핫플 |

### 포천·경기북부 (5)

포천 전용 대형 계정이 없어 경기북부 계정에서 포천 정보를 끌어온다.

| 계정 | 팔로워 | 주제 |
|---|---:|---|
| [@uijeongbu.yangju.pocheon.eats](https://www.instagram.com/uijeongbu.yangju.pocheon.eats/) | 55,033 | 의정부·양주·포천·동두천 맛집 리뷰 |
| [@susu_food_trip](https://www.instagram.com/susu_food_trip/) | 42,692 | 서울·경기북부 맛집·핫플 30초 리뷰 |
| [@jibbapmon](https://www.instagram.com/jibbapmon/) | 12,376 | 경기북부·서울·강원 맛집 탐방 |
| [@yangju_eat_ajossi](https://www.instagram.com/yangju_eat_ajossi/) | 7,578 | 가족과 다니는 경기북부 맛집·핫플 |
| [@uijeongbu_foozim](https://www.instagram.com/uijeongbu_foozim/) | 4,637 | 의정부 맛집·카페 |

### 아이 동반·팝업 (8)

전국/경기권 계정으로 세 지역 게시물도 자주 올라온다.

| 계정 | 팔로워 | 주제 |
|---|---:|---|
| [@cafe.ing](https://www.instagram.com/cafe.ing/) | 153,762 | 카페·맛집·여행·숙소·팝업 |
| [@kai__zip](https://www.instagram.com/kai__zip/) | 128,924 | 숙소·카페·팝업·여행·핫플 |
| [@twoyu._.mom](https://www.instagram.com/twoyu._.mom/) | 112,230 | 아이와 가볼만한곳·가족여행·체험 |
| [@minmin_tour](https://www.instagram.com/minmin_tour/) | 100,430 | 아이와 여행·교육·육아 정보 |
| [@younggwangeee](https://www.instagram.com/younggwangeee/) | 96,829 | 팝업·맛집·카페·여행·핫플 |
| [@honey___pick](https://www.instagram.com/honey___pick/) | 66,971 | 맛집·핫플·카페·팝업·전시 |
| [@yeon.nammae](https://www.instagram.com/yeon.nammae/) | 41,983 | 서울·경기 아이랑 갈만한 곳·체험·캠핑 |
| [@trend._.high](https://www.instagram.com/trend._.high/) | 24,485 | 팝업스토어·핫플·카페 트렌드 |

## 분류 체계

- 분류1 위치: 하남 / 남양주 / 포천·경기북부 / 그 외
- 분류2 종류: 맛집 / 카페 / 놀거리 / 아이동반 / 팝업·행사 / 여행·숙소
- 분류3 세부:
  - 맛집(식당)인 경우: 한식 / 일식 / 중식 / 양식 / 분식
  - 놀거리인 경우: 실내 / 야외 / 체험
- 태그는 여러 개 붙일 수 있다. 예: 아이동반 카페 = 카페 + 아이동반

## 정렬·필터 규칙

- 기본 정렬: 겹침 많은 순 (소개한 인플루언서 수 많은 순), 카드에 "N명이 소개" 표시
- 1명만 소개한 곳: 기본 숨김, 하단 토글로 켜기
- 광고 의심 표시: 같은 기간 동시 게시, 협찬 표시가 있는 경우
- 마감일 처리: 행사 종료일·혜택 마감일을 함께 저장
  - 지난 건 자동 숨김 또는 "종료" 표시
  - 마감 임박한 건 위로
  - 날짜 없는 상시 장소는 계속 노출

## 레이아웃 (초안)

- 상단: 지역 탭 (하남·남양주·포천)
- 그 아래: 종류 칩 (맛집·카페·놀거리·아이동반·팝업)
- 본문: 카드 리스트, 겹침 많은 순
- 카드: 장소명, "N명이 소개", 분류 태그, 마감일, 소개한 계정들
- 하단 토글: 1명만 소개한 곳 보기, 종료된 것 보기

## 온보딩 프로필·맞춤 추천

처음에 프로필을 받아 추천 순서를 매긴다.

- 나이대
- 결혼 유무 (기혼이면 자녀 유무, 자녀 수, 자녀 나이)
- 사는 지역
- 관심 지역 (최대 3개 선택)
- 관심사 (맛집·카페·아이동반·팝업 등)

예: 자녀 나이가 맞으면 아이동반 장소를 위로, 관심 지역 장소를 우선 노출.

## 다음 단계

1. 화면 먼저 만들기 (기능·데이터 구조 우선)
2. UI는 피그마 작업 후 연결하면 디자인대로 수정
