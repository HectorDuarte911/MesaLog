# 🎲 MesaLog

**MesaLog** is a generic board game engine developed in **SWI-Prolog**. Its goal is to provide a declarative, modular, and extensible foundation for defining, running, and analyzing turn-based games, incorporating explainable move validation, adversarial-search-based artificial intelligence, and a user-configurable heuristic system.

The project is framed in an academic context of declarative programming and aims to demonstrate, in an integrated way, concepts such as recursion, unification, backtracking, negation as failure, metaprogramming, operator definition, modularization, and the use of Prolog's dynamic database.

## 🔭 Overview

Instead of implementing each game as an isolated program, MesaLog separates:

- **The game-specific logic** (initial state, legal moves, state transition, win/draw condition, representation, etc.).
- **The common engine infrastructure** (match management, turns, validation, move search, evaluation, explanation, and history).

Thanks to this separation, the same engine can run different games as long as they comply with a common interface. The architecture is designed to facilitate the addition of new games, new heuristics, and different interaction modes without rewriting the core components.

## 🎯 Goals

- Build a **reusable engine** for board games in Prolog.
- Provide a **generic interface** that allows game modules to be interchanged.
- Implement an **AI based on minimax with alpha-beta pruning**.
- Enable **heuristic configuration** through predefined options and user-defined custom definitions.
- Provide a **declarative arbiter** capable of validating moves and explaining why an action is legal or illegal.
- Incorporate **traceability/explainability** of decisions and reasoning (leveraging Prolog's execution model).
- Define a **move DSL** using operators (`op/3`) to express moves in a readable way.
- Record and query **match history and statistics**.
- Maintain a **declarative and immutable** design for the game state.

## ✨ Key Features

- **Generic multi-game engine**: a single foundation for running different board/tabletop games.
- **Interchangeable game modules**: each game implements a common predicate contract.
- **Included games**: Nim, Tic-Tac-Toe, and Connect Four.
- **Adversarial search**: minimax with alpha-beta pruning for AI decision-making.
- **Human and AI move sources**: play interactively through the DSL or let one or both sides be driven by search.
- **Configurable heuristics**:
  - Selection from a catalog of predefined heuristics.
  - Definition of custom heuristics as weighted feature lists.
  - Support for named profiles/configurations.
  - Heuristic-aware minimax/alpha-beta search with one configuration per agent.
- **Arbiter and explainable validation**: legality checking of moves and justification of rejections.
- **Move and state explanation**: support for inspecting why a decision or evaluation was made, including AI evaluations and selected moves.
- **Move DSL**: expressive notation for entering moves.
- **History and statistics**: storage and querying of matches, results, and metrics.
- **Visual web UI**: a local browser interface served by SWI-Prolog with human, AI, and mixed matches, per-side AI configuration, engine explanations, statistics, history, and replay for all three games.
- **Declarative design**: the state is represented as an immutable term transformed through predicates (without destructive mutation of the board).

## 🚀 Quick Start

The fastest way to see the complete system in action is the integration demo. It plays human vs AI and AI vs AI matches, compares heuristic profiles, prints boards with `engine:display_match/1`, records a match, and queries the statistics:

```bash
swipl -q -g "consult('examples/integration_demo.pl'), demo, halt."
```

The other runnable demos focus on one area each:

```bash
swipl -q -g "consult('examples/ai_demo.pl'), demo, halt."
swipl -q -g "consult('examples/heuristics_demo.pl'), demo, halt."
swipl -q -g "consult('examples/statistics_demo.pl'), demo, halt."
```

To play in a browser, start the visual layer and open the printed URL:

```bash
swipl -q examples/web_ui.pl
# MesaLog web UI running at http://localhost:8080/
```

To play from the SWI-Prolog toplevel, load the integration, human, and AI modules, then create a match:

```prolog
?- use_module(src/mesalog), use_module(src/human),
   use_module(src/ai), use_module(src/games/tic_tac_toe).
?- heuristics:load_profiles,
   engine:init_match(tic_tac_toe,
       [x-human, o-ai(alpha_beta, 2, profile(balanced))], Match),
   engine:display_match(Match),
   mesalog:try_step(Match, Outcome).
```

Type DSL moves such as `place x at (2,2)` at the prompt. The complete automated suite is described in [Run Validation Tests](#-run-validation-tests).

## ♟️ Included Games

| Game | Brief description | State type | End condition |
|---|---|---|---|
| **Nim** | A strategy game with heaps/rows of objects; on each turn a player removes elements according to the configured rules. | Heaps and turn | Depends on the variant (e.g., the player who takes the last object loses or wins). |
| **Tic-Tac-Toe** | Two players place their marks on a 3×3 grid trying to align three in a row. | 3×3 board and turn | Three in a row (win) or full board (draw). |
| **Connect Four** | Two players drop pieces into a vertical board trying to align four consecutively. | Board (columns/rows) and turn | Four in a row (win) or full board (draw). |

> The exact definition of rules, internal representation, and supported variants is specified in each game's specific module.

## 🏗️ System Architecture

MesaLog is organized into layers/components with well-defined responsibilities:

1. **Generic game interface (`game`)**  
   Defines the contract that every game must fulfill to integrate with the engine (initial state, turns, legality, transition, terminality, evaluation/utilities, etc.).

2. **Concrete game modules (`games/*`)**  
   Implement the rules and particularities of Nim, Tic-Tac-Toe, and Connect Four according to the common interface.

3. **Match engine (`engine`)**  
   Orchestrates the flow of a match: initialization, move selection, move application, turn alternation, and end detection. The implementation in `src/engine.pl` provides match initialization, status inspection, controller lookup, single-step transitions, a pluggable move-selection hook (`choose_move/5`) for controller-based move sources, and `display_match/1` for a user-facing board/turn/result view. Since Phase 3, each controller-selected move is routed through `arbiter:check_move/4` before a transition is produced.

4. **Module integration (`mesalog`)**  
   Composes core modules, provides game module loading, and defines the error/invalid-move handling flow between the engine and validation components. The implementation in `src/mesalog.pl` loads core modules, resolves/loads game modules from `src/games/`, exposes a multifile `reject_move/4` validation hook, and provides structured outcomes through `validate_move/4`, `try_move/3`, and `try_step/2`. It also surfaces user-readable explanations through `explain_step/3`, `explain_outcome/2`, `outcome_message/2`, `print_outcome/1`, `explain_evaluation/5`, and `explain_selected_move/6`.

5. **Arbiter (`arbiter`)**  
   Verifies that requested moves are valid in the current state and provides reasons for acceptance or rejection.

6. **Artificial intelligence (`ai`)**  
   Implements adversarial search algorithms to select moves. `src/ai.pl` provides minimax plus fail-soft alpha-beta pruning over the generic game contract, with perspective-relative terminal evaluation, matching move-selection APIs, configurable depth limits, a cut-off evaluation hook, and AI controllers for the engine. `src/ai_stats.pl` compares both algorithms by counting expanded successor states.

7. **Heuristics (`heuristics`)**  
   Manages evaluation functions, features, predefined heuristics, custom weighted heuristics, and named profiles. `src/heuristics.pl` defines the common evaluation API, the built-in catalog, the weighted heuristic compiler, and the profile loader; concrete games contribute features through the multifile `known_feature/2` and `feature_value/5` hooks, including extended threat, pressure, and endgame features, while `config/profiles.pl` contributes reusable configurations through the multifile `profile/2` hook.

8. **Explanation and traceability (`explanation`)**  
   Facilitates the interpretation of validations, evaluations, and AI decisions (e.g., why a move was chosen or discarded). `src/explanation.pl` produces structured explanation dicts and routes AI evaluation/selection contexts to `src/ai.pl` through the multifile `explain_evaluation/5` and `explain_selected_move/6` hooks, so AI decisions are traceable through the same surface used for validation and outcomes.

9. **Move language/DSL (`dsl`)**  
   Translates readable move phrases into internal move terms through operators declared with `op/3`. `src/dsl.pl` provides text and term parsing, reverse rendering, operator installation for caller modules, and an end-to-end `try_move/3` that routes the translated move through normal validation and engine execution.

10. **History and statistics (`statistics`)**  
    Records matches, states, moves, and events through dynamic predicates and supports aggregate queries. `src/statistics.pl` stores match metadata/results, numbered state snapshots, move records, and an ordered event timeline under a caller-visible history identifier; `play_match/3` records a match end to end while leaving `engine:step_match/3` pure.

11. **Human move source (`human`)**  
    Installs `human` and `human(Stream)` controllers as `engine:choose_move/5` clauses. `src/human.pl` reads DSL text, validates it through `mesalog:validate_move/4`, and reprompts after parse or legality errors, closing the interactive text → arbiter → engine loop without bypassing validation.

12. **Visual web layer (`web`)**  
    Serves the browser interface and a small JSON API over HTTP. `src/web.pl` is presentation/controller code only: it creates matches with `engine:init_match/3`, applies moves through `mesalog:try_move/3` (and therefore the arbiter), and converts immutable states into JSON-ready dicts. Live matches are kept in an in-memory registry guarded by `with_mutex/2`, while the static shell, styles, and client script live in `web/`.

## 🗂️ Repository Structure

```text
mesalog/
├── README.md
├── .gitignore
├── MesaLog.vbs              # Double-click launcher: hidden server + browser
├── Stop MesaLog.vbs         # Double-click stop for the hidden server
├── config/                  # Configuration files
│   └── profiles.pl          # Named heuristic profiles
├── docs/                    # Additional documentation (if applicable)
├── src/
│   ├── game.pl              # Generic game contract/interface
│   ├── engine.pl            # Match engine and orchestration
│   ├── mesalog.pl           # Module integration, composition, and loading
│   ├── arbiter.pl           # Move and rule validation
│   ├── explanation.pl       # Explanation and traceability
│   ├── ai.pl                # Minimax and alpha-beta pruning
│   ├── ai_stats.pl          # Search statistics and algorithm comparison
│   ├── heuristics.pl        # Predefined and custom heuristics
│   ├── statistics.pl        # Match history and statistics
│   ├── dsl.pl               # Move DSL (op/3)
│   ├── human.pl             # Human move source backed by the DSL
│   ├── web.pl               # HTTP server, JSON API, and in-memory sessions
│   └── games/
│       ├── nim.pl           # Nim implementation
│       ├── tic_tac_toe.pl   # Tic-Tac-Toe implementation
│       └── connect_four.pl  # Connect Four implementation
├── web/                     # Static browser interface served by src/web.pl
│   ├── index.html           # App shell: picker, board, status, move log
│   ├── style.css            # Responsive visual design
│   └── app.js               # Client: fetch API, render boards, send moves
├── examples/                # Runnable demo queries
│   ├── ai_demo.pl           # Phase 4 AI move/comparison/match demo
│   ├── heuristics_demo.pl   # Phase 5 profiles, heuristic search, and per-agent match
│   ├── statistics_demo.pl   # Phase 6 recorded matches, move history, and aggregate reports
│   ├── integration_demo.pl  # Phase 7 human-vs-AI, AI-vs-AI, heuristics, and statistics walkthrough
│   └── web_ui.pl            # Phase 8 web UI launcher
└── tests/                   # Tests and demo queries
    ├── phase1_core_tests.pl         # Phase 1 interface/engine/integration checks
    ├── phase2_nim_tests.pl           # Phase 2 Nim game module checks
    ├── phase2_tic_tac_toe_tests.pl   # Phase 2 Tic-Tac-Toe game module checks
    ├── phase2_connect_four_tests.pl  # Phase 2 Connect Four game module checks
    ├── phase2_conformance_tests.pl   # Phase 2 cross-game conformance checks
    ├── phase3_arbiter_tests.pl       # Phase 3 arbiter validation checks
    ├── phase3_explanation_tests.pl   # Phase 3 explanation and traceability checks
    ├── phase3_engine_integration_tests.pl  # Phase 3 engine/arbiter integration and surfaced explanations
    ├── phase3_conformance_tests.pl   # Phase 3 cross-game arbiter/explanation conformance
    ├── phase4_minimax_tests.pl       # Phase 4 plain minimax checks
    ├── phase4_alpha_beta_tests.pl    # Phase 4 alpha-beta pruning checks
    ├── phase4_search_control_tests.pl # Phase 4 depth control and engine AI controllers
    ├── phase4_validation_tests.pl    # Phase 4 known scenarios and search comparison
    ├── phase5_heuristic_framework_tests.pl # Phase 5 heuristic framework validation
    ├── phase5_feature_extraction_tests.pl # Phase 5 extended feature extraction
    ├── phase5_profiles_tests.pl # Phase 5 named profiles and configuration loading
    ├── phase5_ai_integration_tests.pl # Phase 5 heuristic search and per-agent controllers
    ├── phase5_validation_tests.pl # Phase 5 end-to-end validation and demo checks
    ├── phase6_dsl_tests.pl           # Phase 6 move DSL parsing, translation, and engine integration
    ├── phase6_statistics_tests.pl    # Phase 6 match history recording and clearing
    ├── phase6_statistics_query_tests.pl # Phase 6 aggregate statistics queries
    ├── phase6_validation_tests.pl    # Phase 6 end-to-end DSL/history/statistics validation
    ├── phase7_integration_tests.pl   # Phase 7 cross-module integration checks
    ├── phase7_validation_tests.pl    # Phase 7 representative scenarios and demo checks
    ├── phase7_polish_tests.pl        # Phase 7 display and human-input polish checks
    └── phase8_web_tests.pl           # Phase 8 JSON, AI-turn, replay, statistics, and HTTP checks
```

> This structure reflects the implemented project. Modules are `src/game.pl`, `src/engine.pl`, `src/mesalog.pl`, `src/arbiter.pl`, `src/explanation.pl`, `src/ai.pl`, `src/ai_stats.pl`, `src/heuristics.pl`, `src/dsl.pl`, `src/statistics.pl`, `src/human.pl`, `src/web.pl`, `src/games/nim.pl`, `src/games/tic_tac_toe.pl`, and `src/games/connect_four.pl`, with named profiles in `config/profiles.pl`, static assets in `web/`, validated by `tests/phase1_core_tests.pl`, `tests/phase2_nim_tests.pl`, `tests/phase2_tic_tac_toe_tests.pl`, `tests/phase2_connect_four_tests.pl`, `tests/phase2_conformance_tests.pl`, `tests/phase3_arbiter_tests.pl`, `tests/phase3_explanation_tests.pl`, `tests/phase3_engine_integration_tests.pl`, `tests/phase3_conformance_tests.pl`, `tests/phase4_minimax_tests.pl`, `tests/phase4_alpha_beta_tests.pl`, `tests/phase4_search_control_tests.pl`, `tests/phase4_validation_tests.pl`, `tests/phase5_heuristic_framework_tests.pl`, `tests/phase5_feature_extraction_tests.pl`, `tests/phase5_profiles_tests.pl`, `tests/phase5_ai_integration_tests.pl`, `tests/phase5_validation_tests.pl`, `tests/phase6_dsl_tests.pl`, `tests/phase6_statistics_tests.pl`, `tests/phase6_statistics_query_tests.pl`, `tests/phase6_validation_tests.pl`, `tests/phase7_integration_tests.pl`, `tests/phase7_validation_tests.pl`, `tests/phase7_polish_tests.pl`, and `tests/phase8_web_tests.pl`. The runnable demos are `examples/ai_demo.pl`, `examples/heuristics_demo.pl`, `examples/statistics_demo.pl`, `examples/integration_demo.pl`, and `examples/web_ui.pl`.

## 🌐 Visual Web UI

MesaLog ships with a local browser interface served by SWI-Prolog. It is a thin presentation layer over the same engine: every click is converted to an internal move, validated by the arbiter, applied immutably, and returned as a new view. The same page also drives AI-controlled turns, shows explanations, and browses statistics, history, and replays.

### 🖱️ Double-Click Launch (No Console)

On Windows you do not need to type anything. Double-click **`MesaLog.vbs`** in the project folder. It starts the server in the background with no console window, waits until it answers, and opens the game in your default browser. Double-clicking it again while the server is running just reopens the browser.

To stop the background server, double-click **`Stop MesaLog.vbs`**.

For a desktop icon, right-click `MesaLog.vbs` → **Send to** → **Desktop (create shortcut)**. The launcher also accepts optional arguments: `--port 9090` and `--no-browser`.

If SWI-Prolog is installed in a non-standard folder, set `MESALOG_SWIPL` to the full path of `swipl.exe`, or add its `bin` directory to `PATH`; the launcher also checks the usual `Program Files` locations.

> A single portable `.exe` would have to bundle `web/`, `config/`, and `src/games/`, because those files are loaded at runtime. The launcher provides the same double-click experience today without that packaging step.

### ▶️ Run It

```bash
swipl -q examples/web_ui.pl
```

Open the printed URL (by default `http://localhost:8080/`). Use `Ctrl+C` to stop the server. To choose another port, set `MESALOG_PORT` before starting, or call the toplevel directly:

```powershell
$env:MESALOG_PORT = 9090; swipl -q examples/web_ui.pl
```

```prolog
?- use_module(src/web), web:serve(9090).
```

### 🎮 What You Can Do

- Pick **Nim**, **Tic-Tac-Toe**, or **Connect Four** from the header.
- Start a quick human-vs-AI match, or open **New match** to choose a controller per side.
- Configure each AI side independently: minimax or alpha-beta, a depth limit (including unlimited where the game allows it), and a built-in heuristic or named profile such as `balanced`, `solid`, `tactical`, or `nim_control`.
- Play hotseat human vs human, human vs AI, or watch AI vs AI; AI turns advance automatically in the browser.
- Click cells or drop columns, or use the `Take N` buttons in Nim; only legal moves are enabled.
- Read the **Engine insight** card after every accepted human move and every AI move: move, algorithm, depth, heuristic, score, and a readable message.
- Open **Insights** for aggregate statistics (totals, by game, by controller, by player) and the recorded match history.
- Replay any recorded match frame by frame with the same board renderer used during play.
- Start a new match at any time; the current match is remembered across page reloads.

### 🧩 JSON API

The client only talks to these endpoints:

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/games` | Game catalog: id, name, kind, players, move type, and valid AI algorithms, depths, and heuristics. |
| `POST` | `/api/match` | Create a match from `{"game":"tic_tac_toe","controllers":{...}}`; omitted players default to human. |
| `GET` | `/api/match/:id` | Current view, including controllers, turn owner, and the latest explanation. |
| `POST` | `/api/match/:id/move` | Apply a human move such as `{"type":"place","row":2,"col":3}`, `{"type":"drop","col":4}`, or `{"type":"remove","heap":1,"amount":2}`. |
| `POST` | `/api/match/:id/ai` | Advance exactly one AI-controlled turn; returns the new match view and the selected-move explanation. |
| `GET` | `/api/match/:id/replay` | Numbered replay frames with self-contained state and status for ongoing or finished matches. |
| `GET` | `/api/statistics` | Aggregate totals plus per-game, per-player, and per-controller summaries. |
| `GET` | `/api/history` | Recorded matches with controllers, result, status, and ply count. |
| `GET` | `/` | Static app shell, styles, and client script. |

A match can mix controller styles and per-side AI configuration:

```json
{
  "game": "connect_four",
  "controllers": {
    "red": { "type": "human" },
    "yellow": {
      "type": "ai",
      "algorithm": "alpha_beta",
      "depth": 2,
      "heuristic": "balanced"
    }
  }
}
```

`depth` accepts a number, a numeric string (HTML selects send strings), or `"unlimited"` where the game advertises it. `heuristic` accepts `none`, a built-in name (`material`, `positional`, `mobility`), or a profile name such as `balanced`. Invalid algorithms, depths, or per-game heuristics are rejected at creation time with a readable message.

A successful response has the shape `{"ok":true,"match":{...}}`; the AI endpoint also returns `"explanation"`. Errors use `{"ok":false,"error":"..."}` with `400` for invalid moves, configurations, or turn ownership, and `404` for unknown matches.

### 🏛️ Design Notes

- `src/web.pl` contains no game rules. It delegates creation to `engine:init_match/3`, human moves to `mesalog:try_move/3`, and AI moves to the same search selectors and explanation hooks used by the engine controllers, then passes the selected move through `mesalog:try_move/3` as well. The arbiter remains the single gate for legality.
- AI explanations come from `explanation:explain_selected_move/6` with the `ai_search(Algorithm, Player, Depth, Heuristic)` context, so the message, algorithm, depth, heuristic, and score cannot drift from the search that produced the move. Accepted human moves reuse `explanation:explain_move/5`.
- Live matches are stored in a dynamic registry keyed by UUID and every read-modify-write cycle runs under `with_mutex/2`, because the HTTP server handles requests in worker threads. The browser is prevented from calling the move endpoint on an AI turn and from calling the AI endpoint on a human turn.
- Every live match is also recorded in `src/statistics.pl`, so replay frames and aggregate reports share the same state snapshots. Recording is best-effort: a history failure never makes a legal move unplayable.
- The browser receives JSON-ready dicts (`state`, `status`, `controllers`, `turn`, `legal_moves`, `moves`, `explanation`) and renders them per game kind (`heaps` or `grid`); it never parses Prolog terms. The client is classic JavaScript with no build step.
- Static files are resolved relative to `src/web.pl`, so the server works from any current directory.

## 🔌 Generic Game Interface

Each game module must integrate with the engine through a set of common predicates (contract). The interface is declared in `src/game.pl` as multifile predicates so concrete game modules can provide implementations for each game identifier. The exact signatures may be refined as implementation progresses, but the current contract includes:

| Predicate | Purpose |
|---|---|
| `initial_state(Game, State)` | Unifies `State` with the initial state for `Game`. |
| `initial_player(Game, Player)` | Unifies `Player` with the player who moves first in `Game`. |
| `current_player(Game, State, Player)` | Unifies `Player` with the player to move in `State`. |
| `legal_moves(Game, State, Moves)` | Unifies `Moves` with the list of legal moves available in `State`. |
| `valid_move(Game, State, Move)` | Succeeds if `Move` is legal in `State` (consistent with `legal_moves/3`). |
| `apply_move(Game, State, Move, NewState)` | Produces `NewState` by applying `Move` to `State` without mutating `State`. |
| `terminal_state(Game, State, Result)` | Succeeds if `State` is terminal and unifies `Result` with the outcome (recommended: `win(Player)` or `draw`); fails for non-terminal states. |
| `display_state(Game, State)` | Displays `State` for `Game` in a human-readable form. |
| `features(Game, State, Features)` | Optional hook that unifies `Features` with evaluable characteristics of `State` for heuristic evaluation/analysis. |

**Conventions:**
- `Game` is an atom identifying the game (e.g. `nim`, `tic_tac_toe`, `connect_four`).
- `State` and `Move` are immutable, game-defined terms.
- `apply_move/4` must be a functional state transition (input → output), preserving immutability.
- Game modules extend the contract by adding multifile clauses (e.g. `:- multifile game:initial_state/2.` and `game:initial_state(my_game, State) :- ...`).

## 🤖 Artificial Intelligence

MesaLog includes an AI component for adversarial games based on:

- **Minimax**: exploration of the game tree alternating maximization and minimization levels.
- **Alpha-beta pruning**: an optimization that avoids exploring branches that cannot influence the final decision, while preserving the same result as minimax.

### ⚙️ Configuration

- Selection of the **maximum search depth** (a ply budget or `unlimited`).
- Choice of the **heuristic function** (predefined, weighted, or named profile).
- Evaluation of non-terminal states using heuristics when the depth limit is reached.

The same search algorithm operates over different games, as long as they provide the information required by the generic interface (moves, transition, and evaluation/terminality).

## 🎛️ Configurable Heuristic System

A central requirement of MesaLog is that the evaluation used by the AI is not rigid, but **user-configurable**.

### 1. 📋 Predefined Heuristics

The system provides a catalog of named heuristics that can be selected directly, for example:

```prolog
builtin(material).
builtin(positional).
builtin(mobility).
```

`builtin(material)`, `builtin(positional)`, and `builtin(mobility)` work with every game; each game supplies the underlying feature values described below.

### 2. ⚖️ Custom Weighted Heuristics

The user can define a heuristic as a linear combination of features with weights:

```prolog
?- heuristics:evaluate(
       weighted([center-3, mobility-1, open_threats-5]),
       tic_tac_toe, State, x, Score).
```

Where each pair `(Feature, Weight)` indicates the relative importance of an evaluable feature in the current state.

### 3. 🏷️ Profiles/Configurations

Configurations are reused through named profiles in `config/profiles.pl`:

```prolog
heuristics:profile(aggressive,
                   weighted([open_threats-6, pressure-3, mobility-1])).
heuristics:profile(nim_endgame,
                   weighted([endgame-5, threats-2, mobility-1])).
```

### 🔗 Integration with Search

The selected heuristic is used in node evaluation during minimax/alpha-beta (especially at leaf nodes of the explored depth or in non-terminal states), allowing the AI's behavior to be adjusted without modifying the search algorithm.

### 🤖 Current Search API (Phase 4.1-4.3)

Both search algorithms are available through `src/ai.pl`. Scores are relative to a fixed perspective: `1` for a win, `-1` for a loss, and `0` for a draw.

```prolog
?- ai:minimax(nim, nim_state([1,2], player1), player1, Score).
Score = 1.

?- ai:alpha_beta(nim, nim_state([1,2], player1), player1, Score).
Score = 1.

?- ai:choose_best_move(nim, nim_state([1,2], player1), player1, Move, Score).
Move = remove(2,1),
Score = 1.

?- ai:choose_best_move_alpha_beta(nim, nim_state([1,2], player1), player1, Move, Score).
Move = remove(2,1),
Score = 1.
```

Each predicate also has a depth-limited variant with an extra `Depth` argument (`minimax/5`, `alpha_beta/5`, `choose_best_move/6`, `choose_best_move_alpha_beta/6`). `Depth` is either a non-negative integer (plies) or the atom `unlimited`:

```prolog
?- ai:minimax(nim, nim_state([1,2], player1), player1, 1, Score).
Score = 0.

?- ai:choose_best_move_alpha_beta(nim, nim_state([1,2], player1), player1, 2, Move, Score).
Move = remove(2,1),
Score = 0.
```

When search stops at a non-terminal node, `ai:evaluate/4` supplies the fallback score (`0` by default). Evaluation components can override it by adding clauses to the multifile hook `ai:evaluation_hook/4`. Terminal states are always evaluated from their real result, even when the depth budget is exhausted.

`minimax/4` and `alpha_beta/4` operate only on the generic `game` contract, so the same queries work for any conforming game. Alpha-beta uses a fail-soft window and narrows `Alpha`/`Beta` recursively; with the initial unbounded window it returns the same value as minimax while expanding fewer successor states. Move selection keeps the same first-move-on-ties rule in both algorithms.

### 🎮 AI Controllers for the Engine

AI move sources are installed as clauses of the multifile `engine:choose_move/5` hook, so any match can use them without engine changes:

```prolog
?- engine:init_match(nim, [player1-ai(alpha_beta, 3), player2-first_legal], Match),
   engine:step_match(Match, Move, NextMatch).

?- State = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
   Match = match(tic_tac_toe, State, [x-ai(minimax, 2), o-first_legal]),
   mesalog:explain_step(Match, Outcome, Explanation).
```

Supported controller terms are `ai(minimax)`, `ai(alpha_beta)`, `ai(minimax, Depth)`, `ai(alpha_beta, Depth)`, `ai(minimax, Depth, Heuristic)`, and `ai(alpha_beta, Depth, Heuristic)`. Use `unlimited` as the depth for an unbounded heuristic search. Selected moves still pass through the arbiter in `engine:step_match/3` and `mesalog:try_step/2`.

### 🧠 Heuristic-Aware Search and Per-Agent Controllers (Phase 5.4)

`src/ai.pl` exposes heuristic variants of every search predicate. The extra argument accepts any term understood by `heuristics:evaluate/5`: `builtin(Name)`, `weighted(Pairs)`, or `profile(Name)`:

```prolog
?- heuristics:load_profiles,
   State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
   ai:choose_best_move_alpha_beta(tic_tac_toe, State, x, 2,
                                  profile(balanced), Move, Score).
Move = place(1,2),
Score = -0.15555555555555556.

?- ai:choose_best_move_alpha_beta(tic_tac_toe, State, x, 2,
                                  profile(aggressive), Move, Score).
Move = place(1,3),
Score = 0.025.
```

The heuristic affects only cut-off evaluation. Terminal states are still scored from the real game result, and alpha-beta pruning is unchanged. The sentinel `none` selects the Phase 4 behavior (`ai:evaluation_hook/4` or neutral `0`), so existing callers keep working:

| Phase 4 predicate | Heuristic variant |
|---|---|
| `ai:minimax/5` | `ai:minimax/6` |
| `ai:alpha_beta/5` | `ai:alpha_beta/6` |
| `ai:choose_best_move/6` | `ai:choose_best_move/7` |
| `ai:choose_best_move_alpha_beta/6` | `ai:choose_best_move_alpha_beta/7` |
| `ai:evaluate/4` | `ai:evaluate/5` |

The configuration is validated once with `heuristics:heuristic_terms/3` before the tree is explored, so a bad feature, empty weight list, unknown builtin, or unknown profile fails immediately instead of deep inside a cut-off node. Each player can use a different configuration because the heuristic is part of the controller term:

```prolog
?- heuristics:load_profiles,
   engine:init_match(nim,
       [player1-ai(alpha_beta, 2, profile(nim_endgame)),
        player2-ai(minimax, 2, profile(balanced))], Match),
   engine:step_match(Match, Move, NextMatch).
```

### ✅ Phase 5 Validation and Demo (Phase 5.5)

`tests/phase5_validation_tests.pl` closes the phase by checking shipped profiles on their intended games, score bounds, profile/weighted equivalence, known Nim and Tic-Tac-Toe results, and every configuration error path. `examples/heuristics_demo.pl` exercises the complete stack:

```bash
swipl -q -g "consult('examples/heuristics_demo.pl'), demo, halt."
```

```text
Available heuristic profiles
  [aggressive,balanced,default,nim_control,nim_endgame,solid,tactical]
Heuristic evaluation on a Tic-Tac-Toe position
  builtin(material) -> -0.1111111111111111
  weighted([open_threats-4,pressure-2,mobility-1]) -> -0.1130952380952381
  profile(balanced) -> -0.29444444444444445
  profile(aggressive) -> -0.1125
Alpha-beta depth 2 with different profiles
  profile(balanced): place(1,2) (score -0.15555555555555556)
  profile(solid): place(1,2) (score -0.2380952380952381)
  profile(aggressive): place(1,3) (score 0.025)
  profile(tactical): place(1,3) (score 0.02976190476190476)
Nim match with per-agent heuristics
  player1 plays remove(1,2)
  ...
  finished after 9 plies: win(player1)
```

The demo shows three things at once: evaluation is shared across builtins, weights, and profiles; different configurations can select different moves on the same position; and a match can run with an independent heuristic per agent.

### 📊 Search Comparison and Demo

`src/ai_stats.pl` measures how many successor states each algorithm actually expands, without changing the search code:

```prolog
?- ai_stats:compare_search(nim, nim_state([2,3], player1), player1, 3, Comparison).
Comparison = comparison(report(0, 49), report(0, 33), 16, true).
```

`print_comparison/5` prints the same data, and `examples/ai_demo.pl` provides a runnable demonstration of move selection, comparison, and a full AI-driven match:

```bash
swipl -q -g "consult('examples/ai_demo.pl'), demo, halt."
```

```text
AI move selection
  Nim [3,4,5]: remove(1,2) (score 1)
  Tic-Tac-Toe immediate win: place(1,3) (score 1)
Search comparison: Nim [2,3], depth 3
  minimax:    score 0, nodes 49
  alpha-beta: score 0, nodes 33
  saved nodes: 16, equivalent: true
AI vs first_legal Tic-Tac-Toe match (depth 2)
  ...
  result: win(x)
```

### 🧠 Heuristic Framework API (Phase 5.1-5.2)

`src/heuristics.pl` decouples evaluation from search. A heuristic is either a named built-in or a weighted feature list, and both use the same evaluation path:

```prolog
?- heuristics:available_features(tic_tac_toe, Features).
Features = [center, material, mobility, open_threats, pressure].

?- State = ttt_state([[x,x,e],[o,o,x],[o,e,o]], x),
   heuristics:evaluate(builtin(material), tic_tac_toe, State, x, Score).
Score = -0.1111111111111111.

?- heuristics:evaluate(weighted([center-3, mobility-1]), tic_tac_toe, State, x, Score).
Score = -0.78125.

?- heuristics:feature_value(tic_tac_toe, State, x, open_threats, Score).
Score = -0.125.
```

`builtin(material)`, `builtin(positional)`, and `builtin(mobility)` compile to `weighted([material-1])`, `weighted([center-1])`, and `weighted([mobility-1])`. Custom weights also accept tuple notation, for example `weighted([(center, 3), (mobility, 1)])`.

Every feature value and final score is normalized to `[-1, 1]` relative to the fixed `Perspective` player, matching the AI's terminal score convention. `heuristic_terms/3` validates the configuration before evaluation: unknown features, empty weight lists, malformed pairs, and unknown built-ins raise Prolog errors. Games contribute features by adding clauses to the multifile hooks `heuristics:known_feature/2` and `heuristics:feature_value/5`; individual values can be inspected through `heuristics:feature_value/5` (wrapped in `once/1` when determinism matters).

Phase 5.2 adds two general board features and one Nim endgame feature:

- **`open_threats`** counts immediate winning lines. In Tic-Tac-Toe a threat is a line with two own marks and one empty cell; in Connect Four it is a four-cell line with three own marks and one empty cell. The value is `(own_threats - opponent_threats) / total_lines`.
- **`pressure`** measures accumulated progress on lines that still contain no opponent mark. Each open line contributes one point per own mark, so the value is `(own_pressure - opponent_pressure) / (total_lines * marks_needed)`: `24` for Tic-Tac-Toe (`8 * 3`) and `276` for Connect Four (`69 * 4`).
- **`endgame`** applies only to Nim. With exactly one non-empty heap the player to move can take everything and win, so the value is `+1` for the perspective player and `-1` when the opponent owns the turn.

| Feature | Nim | Tic-Tac-Toe | Connect Four |
|---|---|---|---|
| `material` | neutral (shared heaps) | mark difference / 9 | piece difference / 42 |
| `center` | neutral (no board) | center cell ownership | center-column control / 6 |
| `mobility` | non-empty heaps, relative to the player to move | completable-line difference / 8 | completable-line difference / 69 |
| `open_threats` | - | immediate-win line difference / 8 | immediate-win line difference / 69 |
| `pressure` | - | open-line progress difference / 24 | open-line progress difference / 276 |
| `threats` | zero Nim-sum control | - | - |
| `endgame` | one non-empty heap, relative to the player to move | - | - |

### 🗂️ Named Heuristic Profiles (Phase 5.3)

Profiles give reusable names to heuristic configurations. They live in `config/profiles.pl` as clauses of the multifile `heuristics:profile/2` hook and are loaded with `heuristics:load_profiles/0`:

```prolog
?- heuristics:load_profiles.
true.

?- heuristics:available_profiles(Profiles).
Profiles = [aggressive, balanced, default, nim_control, nim_endgame, solid, tactical].

?- heuristics:heuristic_terms(tic_tac_toe, profile(balanced), Terms).
Terms = [material-2, center-1, mobility-2].

?- heuristics:evaluate(profile(balanced), tic_tac_toe,
                       ttt_state([[x,x,e],[o,o,x],[o,e,o]], x), x, Score).
Score = -0.29444444444444445.
```

A profile may contain `builtin(...)`, `weighted(...)`, or another `profile(...)`, so shared configurations compose; `profile(default)` resolves to `profile(balanced)`. Expansion is game-aware and cycle-safe: an unknown profile raises `domain_error(heuristic_profile, Name)`, a cycle raises `domain_error(profile_cycle, Name)`, and a feature unsupported by the selected game raises `domain_error(feature, Feature)`.

| Profile | Configuration | Intended games |
|---|---|---|
| `balanced` | `material-2, center-1, mobility-2` | all |
| `solid` | `material-3, center-2, mobility-2` | all |
| `default` | `profile(balanced)` | all |
| `aggressive` | `open_threats-6, pressure-3, mobility-1` | Tic-Tac-Toe, Connect Four |
| `tactical` | `open_threats-4, pressure-2, mobility-1` | Tic-Tac-Toe, Connect Four |
| `nim_control` | `threats-3, mobility-2` | Nim |
| `nim_endgame` | `endgame-5, threats-2, mobility-1` | Nim |

`heuristics:load_profile(Name)` loads one `config/<Name>.pl` file, and `heuristics:config_directory(Dir)` reports the resolved configuration directory. A custom profile file declares the multifile hook and contributes clauses:

```prolog
:- multifile heuristics:profile/2.

heuristics:profile(my_profile, weighted([material-2, mobility-1])).
```

Every `.pl` file in `config/` is loaded, so gitignored `config/local_*.pl` files can hold machine-specific profiles without changing tracked configuration.

## ⚖️ Arbiter, Validation, and Explainability

MesaLog includes a **declarative arbiter** responsible for ensuring that matches comply with the rules of the game:

- **Move validation**: determines whether a move is legal in the current state.
- **Justified rejection**: indicates the reason why a move is not valid (incorrect turn, occupied position, out-of-range move, game-specific rule, etc.).
- **State consistency**: helps keep the match within valid transitions.

In addition, the **explanation/traceability** component aims to make aspects of the system's reasoning observable, for example:

- Why a move is accepted or rejected.
- Which conditions are satisfied in a terminal state.
- Which factors influence the heuristic evaluation of a position.
- How, at a high level, the AI's move selection is justified.

This approach leverages the declarative nature of Prolog and its search mechanism (unification, resolution, and backtracking) to provide more transparent explanations.

Engine steps are validated by the arbiter before a transition is produced, and outcomes can be explained in a user-readable form:

```prolog
?- engine:init_match(nim, [player1-fixed(remove(1,1)), player2-first_legal], Match),
   mesalog:explain_step(Match, Outcome, Explanation),
   mesalog:explanation_message(Explanation, Message),
   mesalog:print_outcome(Outcome).
```

`Outcome` is one of `ok(Move, NextMatch)`, `error(Reason)`, or `finished(Result)`; `Explanation` carries the same reason plus a ready-to-display message.

Move verdicts now distinguish acceptance from rejection: `mesalog:explain_move/5` reports a legal move as accepted and reuses the arbiter's structured reason text for invalid moves, so the same explanation surface never labels an accepted move as rejected.

AI decisions use the same explanation surface through namespaced contexts: `ai_evaluation(Perspective, Depth, Heuristic)` for cut-off scores and `ai_search(Algorithm, Perspective, Depth, Heuristic)` for selected moves. The AI clauses are installed by `src/ai.pl` on the Phase 3 multifile hooks, so other explanation extensions remain independent.

```prolog
?- State = ttt_state([[x,e,e],[e,o,e],[e,e,x]], x),
   heuristics:load_profiles,
   mesalog:explain_selected_move(
       tic_tac_toe, State,
       ai_search(alpha_beta, x, 2, profile(balanced)),
       Move, Score, Explanation),
   mesalog:explanation_message(Explanation, Message).
```

## ⌨️ Move DSL

To improve readability and interaction, MesaLog includes a **domain-specific language (DSL)** for expressing moves through operators defined with `op/3`.

Examples:

```prolog
% Nim: remove 2 elements from heap 1
remove 2 from 1.

% Tic-Tac-Toe: place mark x at row 2, column 3
place x at (2,3).

% Connect Four: drop a piece in column 4
drop piece in 4.
```

The DSL decouples how the user expresses a move from its internal representation, maintaining a natural interface without losing precision. `src/human.pl` uses it for interactive play, and `dsl:try_text/3` runs the full parse → validate → apply pipeline.

## 📊 Match History and Statistics

MesaLog uses Prolog's **dynamic database** mechanisms to record match information, enabling later queries about match progress and results.

### 🧰 Implemented Capabilities

- Recording of match metadata, state snapshots, moves, and ordered events through dynamic facts (`assertz/1`), implemented in `src/statistics.pl`.
- Clearing individual or all histories (`retractall/1`) through `clear_history/0,1`.
- Recording APIs `record_match/2`, `record_step/3`, `recorded_step/4`, `finish_history/2`, and `play_match/3`, with direct read access through `history_match/4`, `history_state/3`, `history_move/4`, `history_event/4`, `match_history/5`, `move_count/2`, `move_history/2`, and `last_event/3`.
- Aggregate queries built with `findall/3` and `sort/2`: `completed_match/4`, `match_winner/3`, `draw_match/2`, `match_count/1`, `completed_match_count/1`, `draw_count/1`, `matches_by_game/2`, `wins_by_game/2`, `draws_by_game/2`, `move_count_by_game/2`, `outcomes_by_game/3`, `wins_by_player/2`, `wins_by_controller/2`, `player_statistics/2`, and `controller_statistics/2`.

### 🔍 Query Examples

- List the move history of a match with `move_history/2` or `history_move/4`.
- Obtain wins per player or per game with `wins_by_player/2` and `wins_by_game/2`.
- Compare outcomes by heuristic/configuration with `wins_by_controller/2` and `controller_statistics/2`.
- Analyze draws with `draw_match/2`, `draw_count/1`, and `draws_by_game/2`.
- Summarize a participant with `player_statistics/2`.

## 📐 Declarative Design Principles

- **State immutability**: the game state is represented as a term that is not destructively modified; each move produces a new state.
- **Relations before side effects**: game rules are modeled as predicates that describe what constitutes a valid state or move.
- **Separation of knowledge and control**: the specific rules of each game are kept independent from the search algorithm and the engine.
- **Composability**: heuristics, games, and system components can be combined or replaced with localized changes.
- **Explainability**: decisions and validations are derived from explicit rules, making them easier to inspect.

## 📚 Applied Declarative Programming Concepts

The project is designed to showcase common topics from a declarative programming course in Prolog, including:

- **Lists and recursion**: representation and traversal of boards, heaps, move sequences, and collections of states.
- **Unification and resolution (SLD)**: pattern matching over states and moves, deriving conclusions from rules.
- **Backtracking**: generation and exploration of alternative moves/solutions.
- **Negation as failure and control**: disciplined use of `\+`, `!` (cut), and control predicates where appropriate.
- **Arithmetic and comparison**: evaluation of scores, counts, depths, and numeric conditions.
- **Operators (`op/3`)**: definition of a DSL for moves and/or readable configurations.
- **Metaprogramming**: manipulation of terms/predicates for interpretation, configuration, or explanation.
- **Modularization**: organization of the system into modules with clear interfaces.
- **Deductive and dynamic database**: domain facts/rules together with dynamic recording of matches and statistics.

## 📦 Requirements

- **SWI-Prolog** (recommended: a recent stable version, e.g. 11.x).
- An operating system compatible with SWI-Prolog (Windows, Linux, or macOS).
- (Optional, for development) Git.

### ✅ Installation Check

```bash
swipl --version
```

On Windows, if the command is not recognized, it can be run directly from the installation path (for example, `C:\Program Files\swipl\bin\swipl.exe`) or that folder can be added to the `PATH`.

## 🚀 Usage

### 📥 Load the System

```prolog
% Load core modules (contract, engine, integration)
?- use_module(src/mesalog).

% Load the interactive human move source when needed
?- use_module(src/human).

% Load AI move sources (this also loads the heuristics module)
?- use_module(src/ai).

% Or load modules individually
?- [src/game, src/engine, src/mesalog].
```

### 🧪 Run Validation Tests

```bash
# Phase 1 core tests
swipl -q -g "consult('tests/phase1_core_tests.pl'), run_tests, halt."

# Phase 2 Nim tests
swipl -q -g "consult('tests/phase2_nim_tests.pl'), run_tests, halt."

# Phase 2 Tic-Tac-Toe tests
swipl -q -g "consult('tests/phase2_tic_tac_toe_tests.pl'), run_tests, halt."

# Phase 2 Connect Four tests
swipl -q -g "consult('tests/phase2_connect_four_tests.pl'), run_tests, halt."

# Phase 2 conformance tests
swipl -q -g "consult('tests/phase2_conformance_tests.pl'), run_tests, halt."

# Phase 3 arbiter tests
swipl -q -g "consult('tests/phase3_arbiter_tests.pl'), run_tests, halt."

# Phase 3 explanation tests
swipl -q -g "consult('tests/phase3_explanation_tests.pl'), run_tests, halt."

# Phase 3 engine integration tests
swipl -q -g "consult('tests/phase3_engine_integration_tests.pl'), run_tests, halt."

# Phase 3 cross-game conformance tests
swipl -q -g "consult('tests/phase3_conformance_tests.pl'), run_tests, halt."

# Phase 4 minimax tests
swipl -q -g "consult('tests/phase4_minimax_tests.pl'), run_tests, halt."

# Phase 4 alpha-beta tests
swipl -q -g "consult('tests/phase4_alpha_beta_tests.pl'), run_tests, halt."

# Phase 4 search control tests
swipl -q -g "consult('tests/phase4_search_control_tests.pl'), run_tests, halt."

# Phase 4 validation and comparison tests
swipl -q -g "consult('tests/phase4_validation_tests.pl'), run_tests, halt."

# Phase 5 heuristic framework tests
swipl -q -g "consult('tests/phase5_heuristic_framework_tests.pl'), run_tests, halt."

# Phase 5 feature extraction tests
swipl -q -g "consult('tests/phase5_feature_extraction_tests.pl'), run_tests, halt."

# Phase 5 profile and configuration tests
swipl -q -g "consult('tests/phase5_profiles_tests.pl'), run_tests, halt."

# Phase 5 heuristic search and per-agent controller tests
swipl -q -g "consult('tests/phase5_ai_integration_tests.pl'), run_tests, halt."

# Phase 5 end-to-end validation and demo tests
swipl -q -g "consult('tests/phase5_validation_tests.pl'), run_tests, halt."

# Phase 6 move DSL tests
swipl -q -g "consult('tests/phase6_dsl_tests.pl'), run_tests, halt."

# Phase 6 match history tests
swipl -q -g "consult('tests/phase6_statistics_tests.pl'), run_tests, halt."

# Phase 6 aggregate statistics query tests
swipl -q -g "consult('tests/phase6_statistics_query_tests.pl'), run_tests, halt."

# Phase 6 end-to-end validation and statistics demo tests
swipl -q -g "consult('tests/phase6_validation_tests.pl'), run_tests, halt."

# Phase 7 cross-module integration tests
swipl -q -g "consult('tests/phase7_integration_tests.pl'), run_tests, halt."

# Phase 7 representative scenarios and demo tests
swipl -q -g "consult('tests/phase7_validation_tests.pl'), run_tests, halt."

# Phase 7 display and human-input polish tests
swipl -q -g "consult('tests/phase7_polish_tests.pl'), run_tests, halt."

# Phase 8 web JSON, AI-turn, replay, statistics, and live HTTP tests
swipl -q -g "consult('tests/phase8_web_tests.pl'), run_tests, halt."

# Heuristic profiles, search, and per-agent match demo
swipl -q -g "consult('examples/heuristics_demo.pl'), demo, halt."

# Recorded matches, move history, and aggregate statistics demo
swipl -q -g "consult('examples/statistics_demo.pl'), demo, halt."

# Human vs AI, AI vs AI, heuristic comparison, and history/statistics walkthrough
swipl -q -g "consult('examples/integration_demo.pl'), demo, halt."

# All current tests
swipl -q -g "consult('tests/phase1_core_tests.pl'), consult('tests/phase2_nim_tests.pl'), consult('tests/phase2_tic_tac_toe_tests.pl'), consult('tests/phase2_connect_four_tests.pl'), consult('tests/phase2_conformance_tests.pl'), consult('tests/phase3_arbiter_tests.pl'), consult('tests/phase3_explanation_tests.pl'), consult('tests/phase3_engine_integration_tests.pl'), consult('tests/phase3_conformance_tests.pl'), consult('tests/phase4_minimax_tests.pl'), consult('tests/phase4_alpha_beta_tests.pl'), consult('tests/phase4_search_control_tests.pl'), consult('tests/phase4_validation_tests.pl'), consult('tests/phase5_heuristic_framework_tests.pl'), consult('tests/phase5_feature_extraction_tests.pl'), consult('tests/phase5_profiles_tests.pl'), consult('tests/phase5_ai_integration_tests.pl'), consult('tests/phase5_validation_tests.pl'), consult('tests/phase6_dsl_tests.pl'), consult('tests/phase6_statistics_tests.pl'), consult('tests/phase6_statistics_query_tests.pl'), consult('tests/phase6_validation_tests.pl'), consult('tests/phase7_integration_tests.pl'), consult('tests/phase7_validation_tests.pl'), consult('tests/phase7_polish_tests.pl'), consult('tests/phase8_web_tests.pl'), (run_tests -> halt(0) ; halt(1))"
```

### ▶️ Start a Match

```prolog
% Create a match and play one controller-selected move
?- use_module(src/human), use_module(src/ai),
   use_module(src/games/tic_tac_toe),
   heuristics:load_profiles,
   engine:init_match(tic_tac_toe,
       [x-human, o-ai(alpha_beta, 2, profile(balanced))], Match),
   engine:display_match(Match),
   mesalog:try_step(Match, Outcome).

% Let two AI configurations play and record the match
?- use_module(src/statistics),
   use_module(src/games/nim),
   engine:init_match(nim,
       [player1-ai(alpha_beta, 2, profile(nim_endgame)),
        player2-ai(minimax, 2, profile(balanced))], Match),
   statistics:play_match(Match, Id, Final),
   statistics:match_history(Id, Game, Controllers, InitialState, Result).

% Show any match, including a finished one
?- engine:display_match(Match).
```

### 🎮 Parse and Apply Moves with the DSL

The DSL is implemented in `src/dsl.pl`. It accepts atoms or strings, supports the canonical internal terms, and keeps legality checks in the normal arbiter/engine path.

```prolog
% Read a readable phrase into the internal move term
?- dsl:read_move('remove 2 from 1', nim, nim_state([3,4,5], player1), Move).
Move = remove(1, 2).

?- dsl:read_move("place x at (2,3)", tic_tac_toe,
                 ttt_state([[e,e,e],[e,e,e],[e,e,e]], x), Move).
Move = place(2, 3).

?- dsl:read_move('drop piece in 4', connect_four, State, Move).
Move = drop(4).

% Canonical terms pass through unchanged
?- dsl:parse_move(nim, State, remove(1, 2), Move).

% Render an internal move back to DSL text
?- dsl:move_text(tic_tac_toe, State, place(2, 3), Text).
Text = 'place x at (2,3)'.

% Install the operators in the current module for source-level phrases
?- dsl:install_operators.

% End-to-end: parse, validate through the arbiter, and apply the move
?- engine:init_match(nim, [player1-first_legal, player2-first_legal], Match),
   dsl:try_text(Match, 'remove 2 from 1', Outcome).
Outcome = ok(NextMatch).
```

Invalid phrases raise typed errors (`type_error(integer, ...)`, `domain_error(current_player(x), o)`, `domain_error(dsl_move(Game), Term)`, `syntax_error(...)`), while illegal but well-formed moves return the usual arbiter outcome (for example `error(invalid_amount(amount(99, 3)))`).

### 🧑‍🤝‍🧑 Play Human vs AI

`src/human.pl` installs `human` and `human(Stream)` as engine controllers. Typed lines are DSL phrases without the trailing period; parsing errors and illegal moves are reported and the prompt repeats, so input never bypasses the arbiter. Load `src/human.pl` explicitly to make these controllers available; `examples/integration_demo.pl` and the Phase 7 tests do so.

```prolog
% Interactive: x types DSL moves, o uses alpha-beta with a named profile
?- heuristics:load_profiles,
   engine:init_match(tic_tac_toe,
       [x-human, o-ai(alpha_beta, 2, profile(balanced))], Match),
   mesalog:try_step(Match, Outcome).

% Scripted: read moves from a stream for demos and tests
?- open_string("place x at (2,2).\n", Stream),
   engine:init_match(tic_tac_toe, [x-human(Stream), o-first_legal], Match),
   engine:step_match(Match, Move, Next).
```

### ⚙️ Configure the AI and Heuristics

```prolog
% Inspect and compile a named profile
?- heuristics:load_profiles,
   heuristics:available_profiles(Profiles),
   heuristics:heuristic_terms(tic_tac_toe, profile(balanced), Terms).

% Define a custom weighted heuristic and use it directly in search
?- ai:choose_best_move_alpha_beta(tic_tac_toe, State, x, 3,
       weighted([(center, 3), (mobility, 1), (open_threats, 5)]), Move, Score).

% Give each agent its own profile through the controller term
?- engine:init_match(nim,
       [player1-ai(alpha_beta, 3, profile(nim_endgame)),
        player2-ai(minimax, 2, profile(balanced))], Match).
```

The implemented Phase 5 API is `heuristics:evaluate/5`, `heuristics:heuristic_terms/3`, `heuristics:available_features/2`, `heuristics:load_profiles/0`, and the heuristic-aware search predicates in `src/ai.pl`. Persisting per-agent configurations in the dynamic database remains a future convenience; the controller term already carries the heuristic explicitly.

### 📈 Record and Query Match History

Match history is implemented in `src/statistics.pl`. Four dynamic records share a history identifier: match metadata/result, numbered state snapshots, moves, and ordered events.

```prolog
% Play and record a full match; Id is generated when left free
?- engine:init_match(nim, [player1-first_legal, player2-first_legal], Match),
   statistics:play_match(Match, Id, FinalMatch).
Id = 1,
FinalMatch = match(nim, nim_state([0,0,0], player1), _).

% Read the match metadata, initial state, and final result
?- statistics:match_history(Id, Game, Controllers, InitialState, Result).
Game = nim,
Result = win(player2).

% Inspect recorded moves and numbered states
?- statistics:history_move(Id, 1, Player, Move).
?- statistics:history_state(Id, 0, InitialState).
?- statistics:move_count(Id, Count).

% Inspect the ordered event timeline
?- statistics:history_event(Id, Sequence, Event, Detail).

% Manual recording
?- statistics:record_match(Match, my_match),
   statistics:recorded_step(my_match, Match, Move, NextMatch),
   statistics:finish_history(my_match, Result).

% Clearing one history or all histories
?- statistics:clear_history(my_match).
?- statistics:clear_history.

% Aggregate reports derived from the dynamic records
?- statistics:match_count(Matches),
   statistics:completed_match_count(Completed),
   statistics:draw_count(Draws).

?- statistics:matches_by_game(Game, Matches).
?- statistics:wins_by_game(Game, Wins).
?- statistics:draws_by_game(Game, Draws).
?- statistics:move_count_by_game(Game, Moves).
?- statistics:outcomes_by_game(Game, Outcome, Count).

?- statistics:wins_by_player(Player, Wins).
?- statistics:wins_by_controller(Controller, Wins).
?- statistics:player_statistics(Player, Summary).
?- statistics:controller_statistics(Controller, Summary).

% Move timeline and last event
?- statistics:move_history(Id, Moves).
?- statistics:last_event(Id, Event, Detail).
```

`player_statistics/2` and `controller_statistics/2` return `summary(Games, Wins, Losses, Draws)` over completed matches. For a player, `Games` counts completed matches in which the player appears; for a controller, outcomes are relative to the player using that configuration. `record_match/2` accepts a variable (fresh integer identifier), an atom, or an integer; explicit identifiers must be unused. `record_step/3` records a transition already produced by the engine, `recorded_step/4` combines the engine step and the recording, and `finish_history/2` stores the terminal result and appends an end event. State snapshots are numbered from 0 (initial state), so history remains queryable without replaying the match. Aggregate reports are recomputed on demand from the dynamic records, so `clear_history/0,1` immediately updates every count. `examples/statistics_demo.pl` exercises the complete flow.

## 🚧 Project Status

MesaLog is a **complete implementation of the core engine, games, arbiter, explanations, minimax/alpha-beta AI, configurable heuristics, the move DSL, human/AI move sources, match history, aggregate statistics, and a local visual web UI with AI setup, explanations, insights, and replay**. Phases 1–8 are implemented and covered by automated tests. This README documents the architecture, APIs, commands, and demo scenarios.

**Phase 1 (Core Architecture & Generic Engine) progress:**
- **Completed:** Generic game interface contract (`src/game.pl`), match engine with controller-based step transitions (`src/engine.pl`), module integration/composition and structured validation/error flow (`src/mesalog.pl`), and minimal interface-conformance/smoke validation tests (`tests/phase1_core_tests.pl`).
- **Pending in Phase 1:** none.

**Phase 2 (Base Game Modules) progress:**
- **Completed (Subphase 1 - Nim):** Nim module (`src/games/nim.pl`) implementing the generic `game` contract with immutable `nim_state(Heaps, CurrentPlayer)`, `remove(HeapIndex, Amount)` moves, legal move generation/validation, immutable move application, normal-play terminal detection (`win(Player)`), readable display, and basic evaluable features; validated by `tests/phase2_nim_tests.pl`.
- **Completed (Subphase 2 - Tic-Tac-Toe):** Tic-Tac-Toe module (`src/games/tic_tac_toe.pl`) implementing the generic `game` contract with immutable `ttt_state(Board, CurrentPlayer)`, `place(Row, Col)` moves, 3x3 board representation (`x`, `o`, `e`), legal move generation/validation, immutable move application, win/draw terminal detection, readable display, and basic evaluable features; validated by `tests/phase2_tic_tac_toe_tests.pl`.
- **Completed (Subphase 3 - Connect Four):** Connect Four module (`src/games/connect_four.pl`) implementing the generic `game` contract with immutable `c4_state(Board, CurrentPlayer)`, `drop(Column)` moves, 6x7 board representation (`red`, `yellow`, `e`), gravity-based placement, legal move generation/validation, immutable move application, four-in-a-row win/draw terminal detection, readable display, and basic evaluable features; validated by `tests/phase2_connect_four_tests.pl`.
- **Completed (Final subphase - Conformance and consistency):** Cross-game conformance/smoke tests (`tests/phase2_conformance_tests.pl`) verify that Nim, Tic-Tac-Toe, and Connect Four satisfy the generic `game` contract and run through the generic `engine` and `mesalog` integration flow without game-specific core changes.
- **Pending in Phase 2:** none.

**Phase 3 (Arbiter, Explanation, and Traceability) progress:**
- **Completed (Subphase 1 - Arbiter):** Arbiter module (`src/arbiter.pl`) centralizes move validation with structured reasons (shape/bounds/occupancy/amount/column-full/terminal), integrated into `mesalog:validate_move/4` while preserving `reject_move/4` hook precedence.
- **Completed (Subphase 1 - Explanation):** Explanation module (`src/explanation.pl`) provides human-readable move/status explanations and is exposed through `mesalog:explain_move/5` and `mesalog:explain_status/4`.
- **Completed (Subphase 2 - Explanation and traceability):** Extended explanation support with explicit terminal-result explanations, AI-ready `explain_evaluation/5` and `explain_selected_move/6` multifile hooks, and `explanation_message/2`; all exposed through `mesalog`. Validated by `tests/phase3_explanation_tests.pl`.
- **Completed (Subphase 3 - Engine integration):** `engine:step_match/3` routes controller-selected moves through `arbiter:check_move/4` before applying them. `mesalog` adds user-facing outcome explanations through `explain_step/3`, `explain_outcome/2`, `outcome_message/2`, and `print_outcome/1`, keeping validation reasons traceable to readable messages. Validated by `tests/phase3_engine_integration_tests.pl`.
- **Completed (Final subphase - Cross-game validation):** `tests/phase3_conformance_tests.pl` verifies legal/illegal moves and expected explanations across Nim, Tic-Tac-Toe, and Connect Four. It checks that arbiter verdicts agree with game rules, that structured reasons survive through `validate_move/4`, `try_move/3`, `try_step/2`, and `explain_step/3`, that every reason has a readable message, that engine steps honor the same gate, and that terminal states are explained consistently.
- **Pending in Phase 3:** none. Concrete AI evaluation/selection hook clauses and richer user interfaces are deferred to the AI, heuristic, DSL, and integration phases.

**Phase 4 (AI Search: Minimax & Alpha-Beta) progress:**
- **Completed (Subphase 1 - Minimax):** AI module (`src/ai.pl`) implements plain minimax over the generic `game` contract. It evaluates terminal results relative to a fixed perspective (`1` win, `-1` loss, `0` draw), alternates maximizing/minimizing roles from `game:current_player/3`, explores successors with `game:legal_moves/3` and immutable `game:apply_move/4`, and exposes `minimax/4` plus `choose_best_move/5`. Validated by `tests/phase4_minimax_tests.pl` with a deterministic test tree and real Nim/Tic-Tac-Toe positions.
- **Completed (Subphase 2 - Alpha-beta pruning):** `src/ai.pl` adds `alpha_beta/4` and `choose_best_move_alpha_beta/5`. The search is fail-soft, uses the same terminal evaluation and game hooks as minimax, tightens `Alpha`/`Beta` through maximizing and minimizing nodes, and skips branches that cannot change the root decision. Validated by `tests/phase4_alpha_beta_tests.pl`, which checks score and move equivalence on real Nim/Tic-Tac-Toe positions and counts expanded nodes through a counting wrapper to confirm pruning.
- **Completed (Subphase 3 - Search control):** `src/ai.pl` unifies both algorithms under a depth parameter. `minimax/5`, `alpha_beta/5`, `choose_best_move/6`, and `choose_best_move_alpha_beta/6` accept a ply budget or `unlimited`; terminal states are evaluated before the cut-off check, and non-terminal cut-off nodes use `ai:evaluate/4` (neutral `0` by default, overridable through the multifile hook `ai:evaluation_hook/4`). AI move sources are installed as `ai(minimax)`, `ai(alpha_beta)`, `ai(minimax, Depth)`, and `ai(alpha_beta, Depth)` clauses of the multifile `engine:choose_move/5` hook, so `engine:step_match/3` and `mesalog:explain_step/3` work with AI controllers. Validated by `tests/phase4_search_control_tests.pl`.
- **Completed (Subphase 4 - Validation and comparison):** `src/ai_stats.pl` adds `search_report/6`, `compare_search/5`, and `print_comparison/5`, counting expanded successors through a multifile counting wrapper without changing search code. `tests/phase4_validation_tests.pl` checks known Nim/Tic-Tac-Toe results (zero-position losses, winning moves, immediate wins, blocks), minimax/alpha-beta equivalence with and without depth limits, and that alpha-beta expands fewer nodes while returning the same score. `examples/ai_demo.pl` demonstrates move selection, search comparison, and a complete AI-driven engine match.
- **Pending in Phase 4:** none. Phase 4 is complete; later phases add configurable heuristics, the move DSL, and history/statistics.

**Phase 5 (User-Configurable Heuristic System) progress:**
- **Completed (Subphase 1 - Heuristic framework):** `src/heuristics.pl` defines the common evaluation API with `evaluate/5`, `heuristic_terms/3`, `available_features/2`, `builtin_heuristic/2`, `feature_value/5`, and `perspective_sign/3`. It supports `builtin(material)`, `builtin(positional)`, `builtin(mobility)`, and custom `weighted(...)` lists, validates configurations with `must_be/2` and explicit domain errors, and normalizes every score to `[-1, 1]` relative to a fixed perspective. Nim, Tic-Tac-Toe, and Connect Four contribute game-specific features through multifile `known_feature/2` and `feature_value/5` clauses; Nim declares `material` and `center` as neutral because its heaps are shared. Validated by `tests/phase5_heuristic_framework_tests.pl`.
- **Completed (Subphase 2 - Feature extraction and evaluation):** extended game features with consistent perspective-relative normalization. Tic-Tac-Toe and Connect Four add `open_threats` (immediate winning-line difference divided by 8 and 69 lines respectively) and `pressure` (progress over open lines divided by `24` and `276`). Nim adds `endgame`, which recognizes the single-non-empty-heap immediate win for the player to move. Feature extraction reuses the existing `line/1`, `line4/1`, `line_marks/3`, and `game:features/3` helpers instead of duplicating board scans. Validated by `tests/phase5_feature_extraction_tests.pl`.
- **Completed (Subphase 3 - Named profiles and configuration loading):** `src/heuristics.pl` adds the multifile `profile/2` hook plus `load_profiles/0`, `load_profile/1`, `available_profiles/1`, and `config_directory/1`. `config/profiles.pl` defines reusable `balanced`, `solid`, `default`, `aggressive`, `tactical`, `nim_control`, and `nim_endgame` profiles through `heuristics:profile/2`. Profiles compile through the same `heuristic_terms/3` path as builtins and weighted heuristics, may reference other profiles, are validated per game, and detect cycles with an explicit `domain_error(profile_cycle, Name)`. Validated by `tests/phase5_profiles_tests.pl`.
- **Completed (Subphase 4 - AI integration):** `src/ai.pl` adds heuristic variants `minimax/6`, `alpha_beta/6`, `choose_best_move/7`, `choose_best_move_alpha_beta/7`, and `evaluate/5`, with `none` preserving the Phase 4 fallback. Each heuristic is validated once before search and then threaded through every cut-off node, so terminal scoring and pruning behavior are unchanged. Engine controllers accept `ai(Algorithm, Depth, Heuristic)`, allowing each player to use a different builtin, weighted configuration, or named profile. Validated by `tests/phase5_ai_integration_tests.pl`.
- **Completed (Subphase 5 - Validation and demos):** `tests/phase5_validation_tests.pl` checks all shipped profiles on their intended games, score bounds, profile/weighted search equivalence, known Nim and Tic-Tac-Toe results, and the full configuration error surface. `examples/heuristics_demo.pl` demonstrates profile discovery, uniform evaluation across builtins/weights/profiles, different profiles choosing different moves, and a complete match with one heuristic per agent.
- **Pending in Phase 5:** none. Phase 5 is complete; Phase 6 adds the move DSL, match history, and statistics.

**Phase 6 (DSL, History, and Statistics) progress:**
- **Completed (Subphase 1 - Move DSL):** `src/dsl.pl` declares readable operators with `op/3` and translates phrases such as `remove 2 from 1.`, `place x at (2,3).`, and `drop piece in 4.` into the internal `remove(Heap, Amount)`, `place(Row, Col)`, and `drop(Column)` terms. `read_move/4` accepts atoms or strings and parses with the DSL operator table, `parse_move/4` translates already parsed terms, `move_text/4` renders moves back to readable text, and `install_operators/0,1` copies the operators into caller modules. Tic-Tac-Toe validates that an explicit mark matches the player to move. Legality remains in the arbiter: `try_text/3` resolves the game/state from a match, parses the phrase, and routes the internal move through `mesalog:try_move/3`. Validated by `tests/phase6_dsl_tests.pl`.
- **Completed (Subphase 2 - Match history):** `src/statistics.pl` records match metadata/results, numbered state snapshots, moves, and an ordered event timeline in the dynamic database. Identifiers are generated or supplied explicitly, and explicit identifiers cannot overwrite an existing history. `record_match/2` captures metadata and the initial state, `record_step/3` stores a transition and its resulting state, `recorded_step/4` combines an engine step with recording, `finish_history/2` stores the terminal result, and `play_match/3` records a complete match without changing `engine:step_match/3`. `match_history/5`, `move_count/2`, and the `history_*` predicates expose the records, while `clear_history/0,1` remove all or one history. Validated by `tests/phase6_statistics_tests.pl`.
- **Completed (Subphase 3 - Statistics and queries):** `src/statistics.pl` derives aggregate reports on demand with `findall/3` and `sort/2`, so no counters duplicate the dynamic records. `completed_match/4`, `match_winner/3`, and `draw_match/2` filter results; `match_count/1`, `completed_match_count/1`, and `draw_count/1` count matches; `matches_by_game/2`, `wins_by_game/2`, `draws_by_game/2`, `move_count_by_game/2`, and `outcomes_by_game/3` report per-game distributions; `wins_by_player/2`, `wins_by_controller/2`, `player_statistics/2`, and `controller_statistics/2` summarize participants and configurations as `summary(Games, Wins, Losses, Draws)`. `move_history/2` and `last_event/3` expose timelines. Ground arguments are matched deterministically and free arguments enumerate. Validated by `tests/phase6_statistics_query_tests.pl`.
- **Completed (Subphase 4 - Validation and demos):** `tests/phase6_validation_tests.pl` combines the DSL, history, and statistics: readable text is parsed and recorded, recorded moves round-trip through `move_text/4` and `read_move/4`, full Nim/Tic-Tac-Toe/Connect Four matches keep their known results and ply counts, recording leaves engine results unchanged, clearing resets every report, and the demonstration runs. `examples/statistics_demo.pl` records three engine matches and a scripted draw, then prints move history, per-game outcomes, per-player summaries, and per-controller summaries.
- **Pending in Phase 6:** none. Phase 6 is complete; Phase 7 covers final integration, testing, and documentation.

**Phase 7 (Integration, Testing, and Finalization) progress:**
- **Completed (Subphase 1 - End-to-end integration):** `src/human.pl` adds `human` and `human(Stream)` controllers that read DSL text, validate through `mesalog:validate_move/4`, and reprompt after parse or legality errors, completing the interactive text → arbiter → engine path. `src/ai.pl` now installs the Phase 3 `explain_evaluation/5` and `explain_selected_move/6` hooks with namespaced `ai_evaluation/3` and `ai_search/4` contexts, so AI scores and selected moves are traceable and cannot drift from the search actually used by the controllers. `src/explanation.pl` reports legal moves as accepted instead of routing them through rejection messages. `tests/phase7_integration_tests.pl` checks the cross-module seams: DSL text through engine validation into recorded history, AI explanations against direct evaluation/search, scripted human controllers, legality of every AI-vs-AI engine step, `ai_stats` comparison consistency, arbiter/explanation message agreement, status explanations for all games, and statistics recorded from heuristic controllers.
- **Completed (Subphase 2 - Testing and demos):** `tests/phase7_validation_tests.pl` adds representative scenarios: known full-match results for Nim (`win(player2)`, 12 plies), Tic-Tac-Toe (`win(x)`, 7 plies), and Connect Four (`win(red)`, 19 plies); AI-vs-AI play with different algorithms and heuristic profiles; profile comparison on a fixed position; a scripted human-vs-AI match; history/statistics queries; multi-scenario aggregate checks; and execution checks for the integration and statistics demos. `examples/integration_demo.pl` provides a runnable walkthrough covering human vs AI, AI vs AI, different heuristics, history/statistics, and clearing.
- **Completed (Subphase 3 - Configuration and polish):** `engine:display_match/1` adds a shared user-facing match view that prints the game's board through `game:display_state/2` plus the current turn or terminal result. `src/human.pl` now trims whitespace, ignores blank lines, and accepts an optional trailing period, while still reporting parse/legality errors and reprompting. Stale "later phase" comments in `engine`, `explanation`, `ai`, and `mesalog` were updated to describe the installed hooks. `tests/phase7_polish_tests.pl` covers ongoing/finished display, all three games, whitespace/blank-line input, trailing periods, retry after illegal or unparsable input, end-of-file handling, and the `default` profile.
- **Completed (Subphase 4 - Documentation and release readiness):** `README.md` now documents the implemented quick start, usage, structure, display helper, real configuration syntax, and the final phase status; the integration demo was extended with a match-display section. The full suite passes with 396 tests (384 + 12 polish tests). Suggested release milestone: tag `v1.0.0` after committing this phase.
- **Pending in Phase 7:** none. Phase 7 is complete.

**Phase 8 (Visual Web Layer) progress:**
- **Completed (Subphase 1 - HTTP skeleton and JSON API):** `src/web.pl` starts/stops the SWI-Prolog HTTP server, registers dispatch handlers, serves static files, and exposes `GET /api/games`, `POST /api/match`, `GET /api/match/:id`, and `POST /api/match/:id/move`. Live matches are kept in an in-memory dynamic registry with UUID identifiers and `with_mutex/2` protection. Incoming JSON moves are normalized to internal terms and applied only through `mesalog:try_move/3`, so the arbiter stays authoritative.
- **Completed (Subphase 2 - Board rendering and human moves):** `web/index.html`, `web/style.css`, and `web/app.js` provide a responsive interface with a game selector, board renderers for heaps and grids, legal-move highlighting, turn/status display, move log, result overlay, and new-match controls. The client is a thin `fetch` consumer of the JSON API and never evaluates rules locally.
- **Completed (Subphase 3 - AI controls, heuristics, and explanations):** match creation accepts one controller per player, mixing `human` with `ai(Algorithm)`, `ai(Algorithm, Depth)`, or `ai(Algorithm, Depth, Heuristic)`. The catalog advertises valid algorithms, depths, and per-game heuristics, and invalid configurations are rejected before play. `POST /api/match/:id/ai` advances exactly one AI turn using the same search selectors and explanation hooks as the engine controllers, then validates the selected move through `mesalog:try_move/3`. Match views add `controllers`, `turn`, and `explanation`; the setup dialog configures each side, the **Engine insight** card renders accepted-human and selected-AI reasoning, and the browser advances AI turns automatically while rejecting calls on the wrong turn kind.
- **Completed (Subphase 4 - Statistics, history, and replay):** every web match is recorded in `src/statistics.pl` under its UUID. `GET /api/statistics` summarizes totals plus per-game, per-player, and per-controller results; `GET /api/history` lists recorded matches; and `GET /api/match/:id/replay` returns numbered, self-contained frames for ongoing or finished games. The Insights dialog renders the aggregate tables and history, and the replay dialog steps through frames with the shared board renderer.
- **Completed (Validation):** `tests/phase8_web_tests.pl` now has 33 tests covering state/status/move conversion, controller validation, AI turns and turn guards, explanation payloads, replay frames, history, aggregate statistics, string-normalized depth values, the static shell, and a live HTTP round trip on a dynamic port (catalog, create, human move, rejected human move, AI move, rejected AI move, replay, statistics, history, and assets).
- **Pending in Phase 8:** none. Phase 8 is complete as a local presentation layer; deployment, authentication, and persistent storage remain out of scope.

The project is feature-complete across Phases 1–8, including a working local visual interface for human, AI, and mixed matches with explainability, statistics, and replay.

## 🏁 Release Readiness

- **Automated coverage:** 429 tests across 26 test files, covering Phases 1–8 (396 core tests plus 33 web-layer tests).
- **Runnable demos:** `examples/integration_demo.pl` (full walkthrough), plus `examples/ai_demo.pl`, `examples/heuristics_demo.pl`, `examples/statistics_demo.pl`, and `examples/web_ui.pl`.
- **Web interface:** `swipl -q examples/web_ui.pl`, then open `http://localhost:8080/`; static assets live in `web/` and the API/session layer in `src/web.pl`.
- **Configuration:** named profiles in `config/profiles.pl`; machine-specific overrides can live in gitignored `config/local_*.pl` files.
- **Suggested milestone:** commit the Phase 8 work and tag it `v1.0.0` for delivery; the visual layer is now a complete local interface rather than a post-release extra.

## 👥 Authorship and Context

Project developed in the context of the **Declarative Programming** course (academic term), with an emphasis on the use of SWI-Prolog and the practical application of logic programming paradigm principles.

> **Language convention:** From now on, all source code, identifiers, and comments in this project must be written in English.
