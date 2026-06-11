# Portal UI Spec

This note defines the first UI direction for the SvelteKit Portal. It is based
on four visual directions:

- Operations Console;
- Developer Dashboard;
- Database Detail;
- Create Resource Flow.

The goal is not to copy a specific cloud provider. The Portal should feel like
a serious cloud console for a small self-hosted platform: dense enough for
operations, clear enough for developers, and explicit about safety boundaries.

## Product Feel

The Portal should feel:

- cloud-console-like;
- quiet and utilitarian;
- fast to scan;
- safe for infrastructure operations;
- friendly to developers without becoming a marketing dashboard.

Avoid:

- hero sections;
- decorative gradients, orbs, and illustrations;
- large marketing cards;
- playful or overly colorful visual treatment;
- Kubernetes-first language in primary user flows.

Prefer:

- resource tables;
- detail pages with tabs;
- status badges;
- explicit create flows;
- dry-run and approval affordances;
- audit and ownership visibility.

## Information Architecture

The first navigation model is:

```text
Overview
Compute
Databases
Applications
Approvals
Activity
Settings
```

Top-level selectors:

```text
Tenant / Project
Environment
```

The current MVP can keep only `Project` and `Environment` selectors visible,
but the layout should leave space for future tenant or organization switching.

## Layout Rules

Use a fixed console layout:

```text
top bar
  product identity
  project selector
  environment selector
  search / command entry
  notifications
  account menu

left nav
  primary sections

main content
  page header
  filters or actions
  resource table, detail tabs, or form
```

Rules:

- top bar height should stay stable;
- left nav labels should remain short;
- main content should be dense but not cramped;
- resource pages should not use floating page-section cards;
- repeated resources may use cards or tables;
- cards should use radius `8px` or less;
- controls should not shift layout on hover, loading, or status changes.

## Color And Tokens

Use a neutral console palette with restrained accents.

| Token | Meaning |
| --- | --- |
| background | page background, light gray-blue |
| surface | primary panels and table surfaces |
| border | low-contrast panel and table dividers |
| primary | main action and selected nav, blue |
| success | healthy / ready, green |
| warning | pending / approval / provisioning, amber |
| danger | destructive / failed, red |
| muted text | helper text and metadata |

Do not make the UI a one-color blue theme. Blue is the primary action color,
not the whole product palette.

Initial radius:

| Element | Radius |
| --- | --- |
| Button / input / select | `6px` |
| Panel / repeated card | `8px` |
| Badge | pill |

## Typography

Use system UI or Inter-like sans-serif typography.

Rules:

- page titles: `text-2xl`, semibold;
- table text: `text-sm`;
- metadata/helper text: `text-sm` or `text-xs`;
- no viewport-based font scaling;
- no negative letter spacing;
- compact panels should not use hero-sized headings.

## Page Header Pattern

Every resource list page should use:

```text
Title
short description
primary action on the right
secondary actions next to primary action when needed
```

Example:

```text
Databases                         [Create Branch] [Create Database]
データベースインスタンスの一覧です。
```

Detail pages should use:

```text
Breadcrumb
Resource name + status badge
metadata line
actions
tabs
```

Example:

```text
Databases / app-main
app-main  Healthy
PostgreSQL 17 ・ dev ・ created at ...
```

## Table Pattern

Tables are the default for resource lists.

Use tables for:

- Compute instances;
- Database instances;
- Applications;
- Branches;
- Activity;
- Approvals.

Rules:

- row height should be stable;
- primary resource name is a blue link;
- status is always a badge;
- actions are right-aligned;
- filters sit above the table;
- search stays left of filters;
- refresh is an icon button;
- row click should navigate to detail only when the primary name is clicked.

Recommended columns:

| Resource | Columns |
| --- | --- |
| Databases | Name, Engine, Version, Runtime, Environment, Status, Created, Actions |
| Compute | Name, Image, Size, Power, LAN IP, VM Ready, SSH Ready, Actions |
| Applications | Name, Runtime, Environment, Status, URL, Databases, Actions |
| Approvals | Title, Requester, Resource, Environment, Status, Created, Decision |

## Status Badge Rules

Use these colors:

| State | Tone |
| --- | --- |
| Ready / Healthy / Running / Approved | success |
| Provisioning / Updating / Pending | warning |
| Failed / Rejected | danger |
| Deleting / Stopped | neutral |

Status text should use platform words, not raw Kubernetes condition names, on
primary UI surfaces. Raw condition names can be shown in advanced detail views
later.

## Create Flow Pattern

Use full-page forms for the first MVP.

Why:

- easier to link and screenshot;
- easier to validate later;
- clearer than a modal for infrastructure resources;
- leaves room for dry-run, approval, and generated YAML/plan preview.

Standard layout:

```text
back button + title

main form                           summary side panel
  fields                              selected engine/runtime
  dry run / submit                    approval or safety notes
```

Required create screens:

- Create Database;
- Create Database Branch;
- Create VM.

Common controls:

- text inputs for names;
- selects for engine/image/size/environment;
- disabled selects for fixed MVP fields;
- `Dry run` secondary button;
- `Submit Request` primary button.

Future create screens can add a plan preview after dry-run:

```text
Request
  -> Dry run
  -> Plan / diff / policy result
  -> Submit
  -> Approval if needed
  -> Operation record
```

## Database Detail Pattern

Database detail is the reference pattern for resource detail pages.

Tabs:

```text
Overview
Connection
Branches
Activity
Settings
```

### Overview

Show compact summary cards:

- engine;
- runtime;
- storage;
- branch count;
- status.

### Connection

Show normalized connection fields:

```text
Host
Port
Database
Username
Password
URI
```

Rules:

- password and URI are masked by default;
- copy buttons are icon buttons;
- reveal action uses an eye icon;
- every reveal must be audit logged in the real API;
- `viewer` role must not reveal secrets;
- `prod` reveal should require an additional confirmation step.

The UI can show masked values in mock mode, but real values must come only from
the Platform API. The browser must not talk directly to Kubernetes Secrets.

### Branches

Show DatabaseBranch resources for the parent database.

Columns:

```text
Name
Mode
TTL
Status
Created
```

The MVP mode is `SchemaOnly`. Future modes can be added after they exist in the
API.

### Activity

Show audit and operation events related to the database.

### Settings

Use this for danger-zone actions and advanced configuration.

Destructive operations must:

- use danger styling;
- require approval for prod;
- create an audit record;
- avoid immediate destructive execution in the UI.

## Approval UX

Approvals are first-class, not hidden in activity logs.

Use Approvals page for:

- prod deletion;
- prod database creation when policy requires;
- secret reveal escalation if added later;
- AI-proposed dangerous operations;
- quota override requests.

Approval rows should show:

- title;
- requester;
- resource;
- environment;
- status;
- created time;
- approve/reject actions.

Approval decisions should eventually link to an operation record and policy
evaluation.

## Activity And Audit UX

Activity is a global event stream.

It should include:

- user actions;
- AI-proposed actions;
- API operations;
- secret reveal events;
- approval decisions;
- failures.

Do not hide secret views. A secret view is a user-visible security event.

## AI-Native UI Hooks

The Portal should leave space for AI-assisted infrastructure management, but AI
must operate through explicit safety rails.

AI UI should start as:

- command/search entry in the top bar;
- operation summaries;
- dry-run explanations;
- suggested next actions.

AI must not directly execute destructive operations from chat. It should create
plans, requests, or pull requests that pass through the same dry-run, approval,
and audit paths as human actions.

## Component Inventory

The first reusable UI layer should cover:

- `Button`;
- `Select`;
- `Tabs`;
- `Dialog`;
- `StatusBadge`;
- future `Table`;
- future `PageHeader`;
- future `ResourceSummary`;
- future `SecretField`;
- future `DangerZone`.

Keep the UI layer thin. It should wrap Bits UI and local styling conventions,
not become a large design system too early.

## Current Implementation Target

The current mock should continue toward this shape:

- keep the top bar and left nav;
- keep dense tables for resource lists;
- keep full-page create forms;
- make Database detail the reference detail pattern;
- add detail pages for Compute and Applications later;
- add real empty/error/loading states before API integration;
- add screenshots to PRs manually when Portal screens change.

## Open Decisions

- whether create flows stay full-page or move to right-side drawers later;
- how much information to show in global search;
- whether Project/Environment selectors should update URL state;
- exact role-to-action matrix for owner/developer/viewer;
- exact approval policy for prod actions;
- where AI suggestions appear after the first Platform API exists.
