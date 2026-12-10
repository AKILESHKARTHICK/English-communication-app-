---
name: "SpeakUp Design System"
description: "Clean, friendly, and motivating mobile design system for SpeakUp, an English communication training app for students aged 14–25."
---

## Overview

SpeakUp is an Android English communication training app built for students aged 14 to 25. The visual language is **clean, friendly, modern, and motivating**, pairing generous off-white breathing room with crisp white rounded cards (`16px` radius) and soft ambient shadows.

The tone is encouraging and low-friction: large, readable typography, clear single-focus cards, and warm reward accents keep learners confident and focused on speaking every day without visual clutter.

## Colors

The palette anchors trust and focus in **Primary Deep Blue** (`#1F3A5F`), energizes active speaking states and navigation with **Accent Teal** (`#2A9D8F`), and celebrates streaks and rewards with **Highlight Orange** (`#F4A261`). Surfaces sit on a calm **Background Off-White** (`#F7F9FB`) canvas with pure white elevated cards.

- **Primary Deep Blue (`#1F3A5F`):** Primary buttons, hero progress cards, and key headings. Paired with crisp white text (`#FFFFFF`).
- **Accent Teal (`#2A9D8F`):** Active bottom navigation tab, speaking microphone controls, and interactive highlights. For small text on light backgrounds, use `teal-text` (`#006A60`) to guarantee WCAG AA contrast.
- **Highlight Orange (`#F4A261`):** Daily streaks, XP rewards, and achievement badges. Paired with deep espresso text (`#2F1400`) on solid fills, or soft peach containers (`#FFEDE3`) with `#6F3800` text.
- **Semantic Status:** Success Green (`#2E9E6B`) and Error Red (`#D64545`) are reserved strictly for pronunciation feedback, test results, and validation states.

```yaml
colors:
  primary: "#1F3A5F"
  on-primary: "#FFFFFF"
  primary-container: "#EBF1FF"
  on-primary-container: "#143155"
  accent-teal: "#2A9D8F"
  on-accent-teal: "#00201C"
  teal-text: "#006A60"
  teal-container: "#E6F6F4"
  on-teal-container: "#003731"
  highlight-orange: "#F4A261"
  on-highlight-orange: "#2F1400"
  orange-container: "#FFEDE3"
  on-orange-container: "#6F3800"
  success: "#2E9E6B"
  on-success: "#252525"
  success-container: "#E6F7EE"
  on-success-container: "#003821"
  error: "#D64545"
  on-error: "#0A0A0A"
  error-container: "#FFEDEB"
  on-error-container: "#68000C"
  light:
    background: "#F7F9FB"
    on-background: "#191C1E"
    surface: "#FFFFFF"
    on-surface: "#191C1E"
    surface-variant: "#EFF1F3"
    on-surface-variant: "#5C5F61"
    outline: "#C4C7C9"
    outline-variant: "#E0E3E5"
  dark:
    background: "#11161D"
    on-background: "#E8EDF2"
    surface: "#1A222D"
    on-surface: "#E8EDF2"
    surface-variant: "#242F3D"
    on-surface-variant: "#A8ABB4"
    outline: "#43474E"
    outline-variant: "#2D3744"
```

## Typography

**Poppins** gives headings and action labels a warm, approachable geometry, while **Inter** delivers effortless legibility at `16px` for body text, prompts, and feedback. Numeric metrics and streak counters use `tabular-nums`.

```yaml
typography:
  display-lg:
    fontFamily: "Poppins"
    fontSize: 36px
    fontWeight: 700
    lineHeight: 44px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "Poppins"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 36px
    letterSpacing: -0.25px
  headline-lg:
    fontFamily: "Poppins"
    fontSize: 24px
    fontWeight: 600
    lineHeight: 32px
    letterSpacing: -0.2px
  headline-md:
    fontFamily: "Poppins"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 28px
    letterSpacing: 0px
  title-md:
    fontFamily: "Poppins"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 24px
    letterSpacing: 0px
  body-lg:
    fontFamily: "Inter"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 24px
    letterSpacing: 0px
  body-md:
    fontFamily: "Inter"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Poppins"
    fontSize: 15px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0.1px
  label-md:
    fontFamily: "Inter"
    fontSize: 13px
    fontWeight: 600
    lineHeight: 18px
    letterSpacing: 0.1px
  label-sm:
    fontFamily: "Inter"
    fontSize: 11px
    fontWeight: 600
    lineHeight: 14px
    letterSpacing: 0.2px
```

## Layout & Spacing

Mobile-first Android portrait layout (`390px` reference width) with generous `20px` horizontal page margins, `16px`–`24px` vertical rhythm between sections, and a persistent 5-tab bottom navigation bar (`Home`, `Speaking`, `Test`, `Progress`, `Profile`) anchored at the bottom with safe-area padding. Content scrolls cleanly above the fixed bottom bar.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 12px
  gutter-lg: 16px
  gutter-xl: 24px
  section: 24px
  page-margin: 20px
```

## Elevation & Depth

Hierarchy relies on **tonal contrast and soft ambient shadows** rather than heavy borders. Pure white cards (`#FFFFFF`) float gently above the `#F7F9FB` background using a subtle, diffused shadow (`0 4px 16px rgba(31, 58, 95, 0.06)`), paired with an ultra-light `1px` `outline-variant` border only when grouping interactive controls or list rows.

## Shapes

Friendly, tactile geometry with `16px` (`rounded-lg`) as the signature card radius. Buttons and pills use `12px` (`rounded-md`) or full pill (`rounded-full`) for badges and streak chips. Inner elements nested inside `16px` padded cards step down to `12px` (`rounded-md`).

```yaml
rounded:
  sm: 8px
  DEFAULT: 12px
  md: 12px
  lg: 16px
  xl: 24px
  full: 9999px
```

## Motion & Micro-interaction

Motion feels responsive and encouraging. Tap feedback on cards, tabs, and buttons lands immediately (`100ms`), while progress bars and feedback cards ease smoothly into place (`220ms`). No decorative looping animations.

```yaml
motion:
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 220ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 150ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

- **Tone of voice:** Encouraging, warm, and simple English (CEFR A2–B1 friendly). Short, clear sentences — e.g., *"Ready for 5 minutes of speaking?"* instead of *"Initialize your daily oral proficiency module."*
- **Capitalisation:** Sentence case for headings, card titles, and prompts; short 1–2 word Title Case for bottom navigation tabs (`Home`, `Speaking`, `Test`, `Progress`, `Profile`).
- **Action labels:** Clear verb phrases (*"Start speaking"*, *"Practice now"*, *"Review feedback"*).
- **Numbers & Streaks:** Always show `tabular-nums` for streaks (`7-day streak`), minutes (`12 min`), and scores (`84%`).

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Badge** → `@components/badge.html` — `badge-numeric`, `badge-dot`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Tabs** → `@components/tabs.html` — `tabs-horizontal`, `tabs-with-icon`
