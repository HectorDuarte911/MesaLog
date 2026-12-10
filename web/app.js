/* MesaLog visual layer — client -------------------------------------------------
 *
 * The browser is a thin presentation layer. It never decides whether a move is
 * legal: it sends the structured move to the Prolog server, which validates it
 * through the arbiter and returns the new match view. When the server answers
 * with ok:false, the move is rejected and the toast explains why.
 *
 * AI turns follow the same rule. The browser asks /api/match/:id/ai for one
 * turn; the server runs the AI search selectors, explains the choice, and gates
 * the selected move through the arbiter before returning the next match view.
 */

"use strict";

const PLAYER_NAMES = {
  x: "X",
  o: "O",
  red: "Red",
  yellow: "Yellow",
  player1: "Player 1",
  player2: "Player 2",
};

const state = {
  catalog: [],
  currentGame: "tic_tac_toe",
  setupGame: "tic_tac_toe",
  match: null,
  statistics: null,
  history: [],
  replay: null,
  replayIndex: 0,
  busy: false,
};

const els = {
  gamePicker: document.getElementById("game-picker"),
  newMatch: document.getElementById("new-match"),
  openInsights: document.getElementById("open-insights"),
  players: document.getElementById("players"),
  status: document.getElementById("status"),
  board: document.getElementById("board"),
  hint: document.getElementById("hint"),
  howTo: document.getElementById("how-to"),
  moveLog: document.getElementById("move-log"),
  moveCount: document.getElementById("move-count"),
  overlay: document.getElementById("overlay"),
  overlayResult: document.getElementById("overlay-result"),
  overlayNew: document.getElementById("overlay-new"),
  overlayInsights: document.getElementById("overlay-insights"),
  toast: document.getElementById("toast"),
  explanationKind: document.getElementById("explanation-kind"),
  explanationMessage: document.getElementById("explanation-message"),
  explanationMeta: document.getElementById("explanation-meta"),
  setupDialog: document.getElementById("setup-dialog"),
  setupTitle: document.getElementById("setup-title"),
  setupPlayers: document.getElementById("setup-players"),
  setupStart: document.getElementById("setup-start"),
  insightsDialog: document.getElementById("insights-dialog"),
  statTotals: document.getElementById("stat-totals"),
  statGames: document.getElementById("stat-games"),
  statControllers: document.getElementById("stat-controllers"),
  statPlayers: document.getElementById("stat-players"),
  historyCount: document.getElementById("history-count"),
  matchHistory: document.getElementById("match-history"),
  replayDialog: document.getElementById("replay-dialog"),
  replayTitle: document.getElementById("replay-title"),
  replayBoard: document.getElementById("replay-board"),
  replaySlider: document.getElementById("replay-slider"),
  replayPrev: document.getElementById("replay-prev"),
  replayNext: document.getElementById("replay-next"),
  replayLabel: document.getElementById("replay-label"),
  replayStatus: document.getElementById("replay-status"),
};

let toastTimer = null;
let aiTimer = null;

/* -------------------------------------------------------------------------- */
/* Server API                                                                 */
/* -------------------------------------------------------------------------- */

async function api(path, options = {}) {
  const response = await fetch(path, {
    headers: { "Content-Type": "application/json" },
    ...options,
  });

  let body = null;
  try {
    body = await response.json();
  } catch (_) {
    body = null;
  }

  if (!response.ok || !body || body.ok === false) {
    const message =
      (body && body.error) || `Request failed with status ${response.status}.`;
    throw new Error(message);
  }

  return body;
}

function rememberMatch(id) {
  try {
    localStorage.setItem("mesalog.match", id);
  } catch (_) {
    /* Storage can be unavailable; the session still works in memory. */
  }
}

function recallMatch() {
  try {
    return localStorage.getItem("mesalog.match");
  } catch (_) {
    return null;
  }
}

function forgetMatch() {
  try {
    localStorage.removeItem("mesalog.match");
  } catch (_) {
    /* ignore */
  }
}

/* -------------------------------------------------------------------------- */
/* Boot                                                                       */
/* -------------------------------------------------------------------------- */

async function init() {
  bindEvents();

  try {
    const { games } = await api("/api/games");
    state.catalog = games;
    renderGamePicker();
    await resumeOrCreate();
  } catch (error) {
    els.status.textContent = "Cannot reach the MesaLog server.";
    toast(error.message);
  }
}

function bindEvents() {
  els.newMatch.addEventListener("click", () => openSetup(state.currentGame));
  els.overlayNew.addEventListener("click", () => openSetup(state.currentGame));
  els.overlayInsights.addEventListener("click", openInsights);
  els.openInsights.addEventListener("click", openInsights);
  els.setupStart.addEventListener("click", startMatchFromSetup);

  document.querySelectorAll("[data-close]").forEach((button) => {
    button.addEventListener("click", () => closeDialog(button.dataset.close));
  });

  els.replayPrev.addEventListener("click", () => stepReplay(-1));
  els.replayNext.addEventListener("click", () => stepReplay(1));
  els.replaySlider.addEventListener("input", () => {
    const value = Number(els.replaySlider.value);
    state.replayIndex = Number.isFinite(value) ? value : 0;
    renderReplay();
  });
}

async function resumeOrCreate() {
  const stored = recallMatch();

  if (stored) {
    try {
      const { match } = await api(`/api/match/${encodeURIComponent(stored)}`);
      applyMatch(match);
      return;
    } catch (_) {
      forgetMatch();
    }
  }

  await createQuickMatch(state.currentGame);
}

function applyMatch(match) {
  state.match = match;
  state.currentGame = match.game;
  rememberMatch(match.id);
  render();
}

async function createQuickMatch(gameId) {
  const game = catalogGame(gameId);
  if (!game) {
    return;
  }

  try {
    const { match } = await api("/api/match", {
      method: "POST",
      body: JSON.stringify({
        game: gameId,
        controllers: defaultControllers(game),
      }),
    });
    applyMatch(match);
  } catch (error) {
    toast(error.message);
  }
}

function selectGame(game) {
  openSetup(game);
}

function catalogGame(gameId) {
  return state.catalog.find((game) => game.id === gameId) || null;
}

function defaultControllers(game) {
  const controllers = {};
  game.players.forEach((player, index) => {
    controllers[player] =
      index === 0 ? { type: "human" } : defaultAiSpec(game);
  });
  return controllers;
}

function defaultAiSpec(game) {
  return {
    type: "ai",
    algorithm: game.ai.default_algorithm,
    depth: game.ai.default_depth,
    heuristic: game.ai.default_heuristic,
  };
}

/* -------------------------------------------------------------------------- */
/* Match setup                                                                */
/* -------------------------------------------------------------------------- */

function openSetup(gameId) {
  const game = catalogGame(gameId);
  if (!game) {
    return;
  }

  state.setupGame = gameId;
  els.setupTitle.textContent = game.name;
  els.setupPlayers.replaceChildren();

  game.players.forEach((player, index) => {
    els.setupPlayers.append(setupRow(game, player, index));
  });

  if (!els.setupDialog.open) {
    els.setupDialog.showModal();
  }
}

function setupRow(game, player, index) {
  const row = document.createElement("div");
  row.className = "controller-row";
  row.dataset.player = player;

  const head = document.createElement("div");
  head.className = "controller-head";

  const name = document.createElement("span");
  name.className = `controller-name p-${player}`;

  const dot = document.createElement("span");
  dot.className = "dot";

  const label = document.createElement("span");
  label.textContent = prettyPlayer(player);

  name.append(dot, label);

  const typeSelect = document.createElement("select");
  typeSelect.className = "type-select";
  typeSelect.setAttribute("aria-label", `${prettyPlayer(player)} controller`);
  for (const [value, text] of [
    ["human", "Human"],
    ["ai", "AI"],
  ]) {
    const option = document.createElement("option");
    option.value = value;
    option.textContent = text;
    typeSelect.append(option);
  }
  typeSelect.value = index === 0 ? "human" : "ai";

  head.append(name, typeSelect);

  const fields = document.createElement("div");
  fields.className = "controller-fields";
  fields.hidden = typeSelect.value !== "ai";

  const algorithmSelect = optionSelect(
    "algorithm-select",
    "Algorithm",
    game.ai.algorithms.map((algorithm) => [algorithm, algorithmLabel(algorithm)]),
    game.ai.default_algorithm
  );

  const depthSelect = optionSelect(
    "depth-select",
    "Depth",
    game.ai.depths.map((depth) => [
      String(depth),
      depth === "unlimited" ? "Unlimited" : String(depth),
    ]),
    String(game.ai.default_depth)
  );

  const heuristicSelect = optionSelect(
    "heuristic-select",
    "Heuristic",
    game.ai.heuristics.map((heuristic) => [heuristic.id, heuristic.label]),
    game.ai.default_heuristic
  );

  fields.append(algorithmSelect, depthSelect, heuristicSelect);

  typeSelect.addEventListener("change", () => {
    fields.hidden = typeSelect.value !== "ai";
  });

  row.append(head, fields);
  return row;
}

function optionSelect(className, labelText, options, defaultValue) {
  const wrapper = document.createElement("label");
  wrapper.className = "field";
  wrapper.textContent = labelText;

  const select = document.createElement("select");
  select.className = className;

  for (const [value, text] of options) {
    const option = document.createElement("option");
    option.value = value;
    option.textContent = text;
    select.append(option);
  }

  select.value = defaultValue;
  if (!select.value && options.length) {
    select.value = options[0][0];
  }

  wrapper.append(select);
  return wrapper;
}

function readSetup() {
  const controllers = {};

  for (const row of els.setupPlayers.querySelectorAll(".controller-row")) {
    const player = row.dataset.player;
    const type = row.querySelector(".type-select").value;

    if (type === "human") {
      controllers[player] = { type: "human" };
    } else {
      controllers[player] = {
        type: "ai",
        algorithm: row.querySelector(".algorithm-select").value,
        depth: row.querySelector(".depth-select").value,
        heuristic: row.querySelector(".heuristic-select").value,
      };
    }
  }

  return controllers;
}

async function startMatchFromSetup() {
  const game = state.setupGame;
  const controllers = readSetup();

  els.setupStart.disabled = true;
  try {
    const { match } = await api("/api/match", {
      method: "POST",
      body: JSON.stringify({ game, controllers }),
    });
    els.setupDialog.close();
    applyMatch(match);
  } catch (error) {
    toast(error.message);
  } finally {
    els.setupStart.disabled = false;
  }
}

/* -------------------------------------------------------------------------- */
/* Playing                                                                    */
/* -------------------------------------------------------------------------- */

async function postMove(move) {
  const match = state.match;
  if (state.busy || !match || match.status.type === "finished") {
    return;
  }

  if (match.turn && match.turn.type !== "human") {
    toast("This side is controlled by the AI. Wait for its move.");
    return;
  }

  state.busy = true;
  els.board.classList.add("busy");

  try {
    const { match: next } = await api(
      `/api/match/${encodeURIComponent(match.id)}/move`,
      {
        method: "POST",
        body: JSON.stringify(move),
      }
    );
    applyMatch(next);
  } catch (error) {
    toast(error.message);
  } finally {
    state.busy = false;
    els.board.classList.remove("busy");
    scheduleAiTurn();
  }
}

function scheduleAiTurn() {
  clearTimeout(aiTimer);
  const match = state.match;

  if (
    !match ||
    state.busy ||
    match.status.type !== "ongoing" ||
    !match.turn ||
    match.turn.type !== "ai"
  ) {
    return;
  }

  aiTimer = setTimeout(runAiTurn, 550);
}

async function runAiTurn() {
  const match = state.match;
  if (
    !match ||
    state.busy ||
    match.status.type !== "ongoing" ||
    !match.turn ||
    match.turn.type !== "ai"
  ) {
    return;
  }

  state.busy = true;
  els.board.classList.add("busy");

  let advanced = false;
  try {
    const { match: next } = await api(
      `/api/match/${encodeURIComponent(match.id)}/ai`,
      { method: "POST" }
    );
    advanced = true;
    applyMatch(next);
  } catch (error) {
    toast(error.message);
  } finally {
    state.busy = false;
    els.board.classList.remove("busy");
    if (advanced) {
      scheduleAiTurn();
    }
  }
}

/* -------------------------------------------------------------------------- */
/* Rendering                                                                  */
/* -------------------------------------------------------------------------- */

function render() {
  const match = state.match;
  if (!match) {
    return;
  }

  renderGamePicker();
  renderPlayers(match);
  renderStatus(match);
  renderBoard(match);
  renderMoves(match);
  renderHint(match);
  renderOverlay(match);
  renderExplanation(match);
  scheduleAiTurn();
}

function renderGamePicker() {
  els.gamePicker.replaceChildren();

  for (const game of state.catalog) {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = game.name;
    button.dataset.game = game.id;
    if (game.id === state.currentGame) {
      button.classList.add("active");
    }
    button.addEventListener("click", () => selectGame(game.id));
    els.gamePicker.append(button);
  }
}

function renderPlayers(match) {
  const finished = match.status.type === "finished";
  const winner = finished ? winnerFromResult(match.status.result) : null;

  els.players.replaceChildren();

  for (const player of match.players) {
    const chip = document.createElement("span");
    chip.className = `player-chip p-${player}`;

    const active =
      (match.status.type === "ongoing" && match.status.player === player) ||
      winner === player;
    if (active) {
      chip.classList.add("active");
    }

    const dot = document.createElement("span");
    dot.className = "dot";

    const label = document.createElement("span");
    label.textContent = prettyPlayer(player);

    const controller = (match.controllers || []).find(
      (entry) => entry.player === player
    );
    const tag = document.createElement("span");
    tag.className = "controller-tag";
    tag.textContent = controller && controller.type === "ai" ? "AI" : "Human";

    chip.append(dot, label, tag);
    els.players.append(chip);
  }
}

function renderStatus(match) {
  const finished = match.status.type === "finished";
  const winner = finished ? winnerFromResult(match.status.result) : null;
  const colorPlayer =
    match.status.type === "ongoing" ? match.status.player : winner;

  els.status.className =
    "status" +
    (finished ? " finished" : "") +
    (colorPlayer ? ` p-${colorPlayer}` : "");

  const dot = document.createElement("span");
  dot.className = "dot";

  const text = document.createElement("span");
  text.textContent = statusText(match);

  els.status.replaceChildren(dot, text);
}

function renderBoard(match) {
  renderBoardInto(els.board, match, true);
}

function renderBoardInto(container, match, interactive) {
  if (match.state.kind === "heaps") {
    renderNimInto(container, match, interactive);
  } else {
    renderGridInto(container, match, interactive);
  }
}

function canPlayNow(match, interactive) {
  return (
    interactive &&
    match.status.type !== "finished" &&
    (!match.turn || match.turn.type === "human")
  );
}

function renderGridInto(container, match, interactive) {
  const { rows, cols, board } = match.state;
  const finished = match.status.type === "finished";
  const legal = interactive ? match.legal_moves || [] : [];
  const canPlay = canPlayNow(match, interactive);

  container.className =
    "board grid " + (match.game === "connect_four" ? "c4" : "ttt");
  container.style.setProperty("--cols", cols);
  container.style.setProperty("--rows", rows);
  container.replaceChildren();

  if (match.game === "tic_tac_toe") {
    const winning = finished ? tttWinningCells(board) : new Set();

    for (let row = 0; row < rows; row += 1) {
      for (let col = 0; col < cols; col += 1) {
        const mark = board[row][col];
        const cell = document.createElement("button");
        cell.type = "button";
        cell.className = "cell ttt-cell";
        if (mark !== "e") {
          cell.classList.add(`mark-${mark}`);
        }
        if (winning.has(`${row},${col}`)) {
          cell.classList.add("win");
        }

        const playable =
          canPlay &&
          legal.some(
            (move) =>
              move.type === "place" &&
              move.row === row + 1 &&
              move.col === col + 1
          );

        cell.disabled = !playable;
        cell.setAttribute(
          "aria-label",
          mark === "e"
            ? `Place in row ${row + 1}, column ${col + 1}`
            : `${mark} in row ${row + 1}, column ${col + 1}`
        );

        if (playable) {
          cell.addEventListener("click", () =>
            postMove({ type: "place", row: row + 1, col: col + 1 })
          );
        }

        container.append(cell);
      }
    }
    return;
  }

  const playableCols = new Set(
    legal.filter((move) => move.type === "drop").map((move) => move.col)
  );

  for (let row = 0; row < rows; row += 1) {
    for (let col = 0; col < cols; col += 1) {
      const mark = board[row][col];
      const cell = document.createElement("button");
      cell.type = "button";
      cell.className = "cell c4-cell";
      cell.dataset.col = col + 1;
      if (mark !== "e") {
        cell.classList.add(`mark-${mark}`);
      }

      const playable = canPlay && playableCols.has(col + 1);
      cell.disabled = !playable;
      cell.setAttribute("aria-label", `Drop in column ${col + 1}`);

      if (playable) {
        cell.addEventListener("click", () =>
          postMove({ type: "drop", col: col + 1 })
        );
        cell.addEventListener("mouseenter", () =>
          highlightColumn(container, col + 1, true)
        );
        cell.addEventListener("mouseleave", () =>
          highlightColumn(container, col + 1, false)
        );
      }

      container.append(cell);
    }
  }
}

function renderNimInto(container, match, interactive) {
  const finished = match.status.type === "finished";
  const legal = interactive ? match.legal_moves || [] : [];
  const canPlay = canPlayNow(match, interactive);
  const legalByHeap = new Map();

  for (const move of legal) {
    if (move.type !== "remove") {
      continue;
    }
    if (!legalByHeap.has(move.heap)) {
      legalByHeap.set(move.heap, new Set());
    }
    legalByHeap.get(move.heap).add(move.amount);
  }

  container.className = "board heaps";
  container.replaceChildren();

  match.state.heaps.forEach((count, index) => {
    const heapIndex = index + 1;
    const heap = document.createElement("div");
    heap.className = "heap";

    const head = document.createElement("div");
    head.className = "heap-head";

    const title = document.createElement("span");
    title.className = "heap-title";
    title.textContent = `Heap ${heapIndex}`;

    const countLabel = document.createElement("span");
    countLabel.className = "heap-count";
    countLabel.textContent = `${count} ${count === 1 ? "object" : "objects"} left`;

    head.append(title, countLabel);

    const tokens = document.createElement("div");
    tokens.className = "tokens" + (count === 0 ? " empty-heap" : "");
    for (let i = 0; i < count; i += 1) {
      const token = document.createElement("span");
      token.className = "token";
      tokens.append(token);
    }

    const amounts = legalByHeap.get(heapIndex) || new Set();
    const buttons = document.createElement("div");
    buttons.className = "take-buttons";

    for (let amount = 1; amount <= count; amount += 1) {
      const button = document.createElement("button");
      button.type = "button";
      button.className = "take";
      button.textContent = `Take ${amount}`;
      button.disabled = !canPlay || !amounts.has(amount);
      if (!button.disabled) {
        button.addEventListener("click", () =>
          postMove({ type: "remove", heap: heapIndex, amount })
        );
      }
      buttons.append(button);
    }

    heap.append(head, tokens, buttons);
    container.append(heap);
  });
}

function renderMoves(match) {
  els.moveCount.textContent = `${match.move_count} ${
    match.move_count === 1 ? "ply" : "plies"
  }`;
  els.moveLog.replaceChildren();

  if (!match.moves.length) {
    const empty = document.createElement("li");
    empty.className = "empty";
    empty.textContent = "No moves yet.";
    els.moveLog.append(empty);
    return;
  }

  match.moves.forEach((entry, index) => {
    const item = document.createElement("li");

    const counter = document.createElement("span");
    counter.className = "move-index";
    counter.textContent = `${index + 1}.`;

    const body = document.createElement("div");
    body.className = "move-body";

    const player = document.createElement("span");
    player.className = `move-player p-${entry.player}`;
    player.textContent = prettyPlayer(entry.player);

    const label = document.createElement("span");
    label.className = "move-label";
    label.textContent = entry.move.label;

    body.append(player, label);
    item.append(counter, body);
    els.moveLog.append(item);
  });

  els.moveLog.scrollTop = els.moveLog.scrollHeight;
}

function renderExplanation(match) {
  const explanation = match.explanation || { type: "none" };
  const type = explanation.type || "none";

  if (type === "none") {
    els.explanationKind.textContent = "idle";
    els.explanationMessage.textContent =
      "Play a move or let the AI move to see the engine's reasoning.";
    els.explanationMeta.replaceChildren();
    return;
  }

  const kindLabels = {
    selected_move: "AI move",
    accepted: "accepted",
    evaluation: "evaluation",
  };
  els.explanationKind.textContent = kindLabels[type] || type;

  els.explanationMessage.textContent =
    explanation.message || "The engine accepted this move.";

  const chips = [];
  if (explanation.move && explanation.move !== "none") {
    chips.push([explanation.move.label, true]);
  }
  if (explanation.algorithm && explanation.algorithm !== "none") {
    chips.push([algorithmLabel(explanation.algorithm), false]);
  }
  if (explanation.depth && explanation.depth !== "none") {
    chips.push([`depth ${explanation.depth}`, false]);
  }
  if (explanation.heuristic_label) {
    chips.push([explanation.heuristic_label, false]);
  }
  if (
    explanation.score !== null &&
    explanation.score !== undefined &&
    explanation.score !== "none"
  ) {
    chips.push([`score ${formatScore(explanation.score)}`, false]);
  }

  els.explanationMeta.replaceChildren();
  for (const [text, accent] of chips) {
    const chip = document.createElement("span");
    chip.className = "meta-chip" + (accent ? " accent" : "");
    chip.textContent = text;
    els.explanationMeta.append(chip);
  }
}

const HOW_TO = {
  tic_tac_toe:
    "Players alternate placing X and O on a 3×3 grid. Line up three of your marks in a row, column, or diagonal to win.",
  connect_four:
    "Players alternate dropping discs into one of seven columns. Gravity stacks them from the bottom; connect four in a row to win.",
  nim:
    "Players alternate removing one or more objects from a single heap. The player who takes the last object wins.",
};

function renderHint(match) {
  els.howTo.textContent = HOW_TO[match.game] || "";

  if (match.status.type === "finished") {
    els.hint.textContent = "The match is over. Start a new match to play again.";
    return;
  }

  const turns = {
    tic_tac_toe: "Click an empty cell to place your mark.",
    connect_four: "Click a column to drop your disc.",
    nim: 'Choose a heap and click "Take N" to remove objects.',
  };

  if (match.turn && match.turn.type === "ai") {
    els.hint.textContent = `${prettyPlayer(
      match.status.player
    )} is controlled by the AI — the engine is selecting a move.`;
    return;
  }

  els.hint.textContent = `${prettyPlayer(match.status.player)} to move — ${
    turns[match.game] || ""
  }`;
}

function renderOverlay(match) {
  const finished = match.status.type === "finished";
  els.overlay.hidden = !finished;
  if (finished) {
    els.overlayResult.textContent = statusText(match);
  }
}

/* -------------------------------------------------------------------------- */
/* Statistics and replay                                                      */
/* -------------------------------------------------------------------------- */

async function openInsights() {
  try {
    const [statsResult, historyResult] = await Promise.all([
      api("/api/statistics"),
      api("/api/history"),
    ]);

    state.statistics = statsResult.statistics;
    state.history = historyResult.matches;

    renderStatistics(state.statistics);
    renderHistory(state.history);

    if (!els.insightsDialog.open) {
      els.insightsDialog.showModal();
    }
  } catch (error) {
    toast(error.message);
  }
}

function renderStatistics(stats) {
  const totals = stats.totals || {};
  els.statTotals.replaceChildren();

  for (const [label, value] of [
    ["Matches", totals.matches || 0],
    ["Completed", totals.completed || 0],
    [plural(totals.draws || 0, "Draw", "Draws"), totals.draws || 0],
    [plural(totals.moves || 0, "Ply", "Plies"), totals.moves || 0],
  ]) {
    const card = document.createElement("div");
    card.className = "stat-total";

    const strong = document.createElement("strong");
    strong.textContent = String(value);

    const span = document.createElement("span");
    span.textContent = label;

    card.append(strong, span);
    els.statTotals.append(card);
  }

  renderStatTable(
    els.statGames,
    (stats.games || []).map((row) => [
      row.name,
      `${row.matches} ${plural(row.matches, "match", "matches")} · ${
        row.completed
      } complete · ${row.moves} ${plural(row.moves, "ply", "plies")}`,
    ])
  );

  renderStatTable(
    els.statControllers,
    (stats.controllers || []).map((row) => [
      row.label,
      `${row.games}g · ${row.wins}W-${row.losses}L-${row.draws}D`,
    ])
  );

  renderStatTable(
    els.statPlayers,
    (stats.players || []).map((row) => [
      prettyPlayer(row.player),
      `${row.games}g · ${row.wins}W-${row.losses}L-${row.draws}D`,
    ])
  );
}

function renderStatTable(container, rows) {
  container.replaceChildren();

  if (!rows.length) {
    const empty = document.createElement("p");
    empty.className = "stat-empty";
    empty.textContent = "No completed data yet.";
    container.append(empty);
    return;
  }

  for (const [name, detail] of rows) {
    const line = document.createElement("div");
    line.className = "stat-line";

    const nameSpan = document.createElement("span");
    nameSpan.className = "stat-name";
    nameSpan.textContent = name;

    const detailSpan = document.createElement("span");
    detailSpan.className = "stat-detail";
    detailSpan.textContent = detail;

    line.append(nameSpan, detailSpan);
    container.append(line);
  }
}

function renderHistory(rows) {
  els.historyCount.textContent = `${rows.length} ${
    rows.length === 1 ? "match" : "matches"
  }`;
  els.matchHistory.replaceChildren();

  if (!rows.length) {
    const empty = document.createElement("p");
    empty.className = "stat-empty";
    empty.textContent = "No matches recorded yet.";
    els.matchHistory.append(empty);
    return;
  }

  for (const row of rows) {
    const item = document.createElement("div");
    item.className = "history-item";

    const main = document.createElement("div");
    main.className = "history-main";

    const title = document.createElement("div");
    title.className = "history-title";

    const gameName = document.createElement("span");
    gameName.textContent = row.name;

    const result = document.createElement("span");
    result.className =
      "history-result" + (row.status === "ongoing" ? " ongoing" : "");
    result.textContent = prettyResult(row.result);

    title.append(gameName, result);

    const sub = document.createElement("div");
    sub.className = "history-sub";
    sub.textContent = `${row.move_count} ${plural(
      row.move_count,
      "ply",
      "plies"
    )} · ${(row.controllers || [])
      .map((controller) => `${prettyPlayer(controller.player)}: ${controller.label}`)
      .join("  ·  ")}`;

    main.append(title, sub);

    const actions = document.createElement("div");
    actions.className = "history-actions";

    const replay = document.createElement("button");
    replay.type = "button";
    replay.className = "small-button";
    replay.textContent = "Replay";
    replay.addEventListener("click", () => openReplay(row.id));
    actions.append(replay);

    item.append(main, actions);
    els.matchHistory.append(item);
  }
}

async function openReplay(id) {
  try {
    const { replay } = await api(
      `/api/match/${encodeURIComponent(id)}/replay`
    );
    state.replay = replay;
    state.replayIndex = 0;

    els.replayTitle.textContent = `${replay.name} · ${prettyResult(
      replay.result
    )}`;
    els.replaySlider.max = String(Math.max(0, replay.frames.length - 1));

    if (!els.replayDialog.open) {
      els.replayDialog.showModal();
    }
    renderReplay();
  } catch (error) {
    toast(error.message);
  }
}

function renderReplay() {
  const replay = state.replay;
  if (!replay || !replay.frames.length) {
    return;
  }

  const max = replay.frames.length - 1;
  const index = Math.min(Math.max(state.replayIndex, 0), max);
  state.replayIndex = index;

  const frame = replay.frames[index];
  const pseudoMatch = {
    game: replay.game,
    players: replay.players,
    state: frame.state,
    status: frame.status,
    legal_moves: [],
    turn: null,
    moves: [],
  };

  renderBoardInto(els.replayBoard, pseudoMatch, false);

  els.replaySlider.value = String(index);
  els.replayLabel.textContent = `Step ${frame.step} · ${frame.label}`;
  els.replayStatus.textContent = prettyStatus(frame.status);
  els.replayPrev.disabled = index === 0;
  els.replayNext.disabled = index === max;
}

function stepReplay(delta) {
  if (!state.replay) {
    return;
  }
  const max = state.replay.frames.length - 1;
  state.replayIndex = Math.min(Math.max(state.replayIndex + delta, 0), max);
  renderReplay();
}

/* -------------------------------------------------------------------------- */
/* Helpers                                                                    */
/* -------------------------------------------------------------------------- */

function statusText(match) {
  if (match.status.type === "finished") {
    return prettyResult(match.status.result);
  }

  const player = prettyPlayer(match.status.player);
  if (match.turn && match.turn.type === "ai") {
    return `${player} · ${match.turn.label} thinking…`;
  }
  return `${player} to move`;
}

function prettyStatus(status) {
  if (status.type === "finished") {
    return prettyResult(status.result);
  }
  return `${prettyPlayer(status.player)} to move`;
}

function prettyResult(result) {
  if (!result || result === "ongoing") {
    return "Ongoing";
  }
  if (result === "draw") {
    return "Draw";
  }
  const winner = winnerFromResult(result);
  return winner ? `${prettyPlayer(winner)} wins` : result;
}

function winnerFromResult(result) {
  if (!result) {
    return null;
  }
  const match = /^win\((.+)\)$/.exec(result);
  return match ? match[1] : null;
}

function prettyPlayer(player) {
  return PLAYER_NAMES[player] || player;
}

function plural(count, singular, pluralForm = `${singular}s`) {
  return count === 1 ? singular : pluralForm;
}

function algorithmLabel(algorithm) {
  return algorithm === "alpha_beta" ? "Alpha-beta" : "Minimax";
}

function formatScore(score) {
  const number = Number(score);
  if (!Number.isFinite(number)) {
    return String(score);
  }
  return Number.isInteger(number) ? String(number) : number.toFixed(2);
}

function tttWinningCells(board) {
  const lines = [
    [[0, 0], [0, 1], [0, 2]],
    [[1, 0], [1, 1], [1, 2]],
    [[2, 0], [2, 1], [2, 2]],
    [[0, 0], [1, 0], [2, 0]],
    [[0, 1], [1, 1], [2, 1]],
    [[0, 2], [1, 2], [2, 2]],
    [[0, 0], [1, 1], [2, 2]],
    [[0, 2], [1, 1], [2, 0]],
  ];

  for (const line of lines) {
    const [a, b, c] = line;
    const value = board[a[0]][a[1]];
    if (
      value !== "e" &&
      value === board[b[0]][b[1]] &&
      value === board[c[0]][c[1]]
    ) {
      return new Set(line.map(([row, col]) => `${row},${col}`));
    }
  }

  return new Set();
}

function highlightColumn(container, col, on) {
  if (on) {
    container.classList.add("col-hover");
  } else {
    container.classList.remove("col-hover");
  }

  container
    .querySelectorAll(`.c4-cell[data-col="${col}"]`)
    .forEach((cell) => cell.classList.toggle("in-hover-col", on));
}

function closeDialog(id) {
  const dialog = document.getElementById(id);
  if (dialog && dialog.open) {
    dialog.close();
  }
}

function toast(message) {
  els.toast.textContent = message;
  els.toast.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => els.toast.classList.remove("show"), 4200);
}

document.addEventListener("DOMContentLoaded", init);
