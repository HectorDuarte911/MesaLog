/* MesaLog visual layer — client -------------------------------------------------
 *
 * The browser is a thin presentation layer. It never decides whether a move is
 * legal: it sends the structured move to the Prolog server, which validates it
 * through the arbiter and returns the new match view. When the server answers
 * with ok:false, the move is rejected and the toast explains why.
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
  match: null,
  busy: false,
};

const els = {
  gamePicker: document.getElementById("game-picker"),
  newMatch: document.getElementById("new-match"),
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
  toast: document.getElementById("toast"),
};

let toastTimer = null;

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
  els.newMatch.addEventListener("click", newMatch);
  els.overlayNew.addEventListener("click", newMatch);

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

async function resumeOrCreate() {
  const stored = recallMatch();

  if (stored) {
    try {
      const { match } = await api(`/api/match/${encodeURIComponent(stored)}`);
      state.match = match;
      state.currentGame = match.game;
      render();
      return;
    } catch (_) {
      forgetMatch();
    }
  }

  await newMatch();
}

async function newMatch() {
  try {
    const { match } = await api("/api/match", {
      method: "POST",
      body: JSON.stringify({ game: state.currentGame }),
    });
    state.match = match;
    rememberMatch(match.id);
    render();
  } catch (error) {
    toast(error.message);
  }
}

async function selectGame(game) {
  if (state.currentGame === game && state.match) {
    return;
  }
  state.currentGame = game;
  renderGamePicker();
  await newMatch();
}

async function postMove(move) {
  if (state.busy || !state.match || state.match.status.type === "finished") {
    return;
  }

  state.busy = true;
  els.board.classList.add("busy");

  try {
    const { match } = await api(
      `/api/match/${encodeURIComponent(state.match.id)}/move`,
      {
        method: "POST",
        body: JSON.stringify(move),
      }
    );
    state.match = match;
    rememberMatch(match.id);
    render();
  } catch (error) {
    toast(error.message);
  } finally {
    state.busy = false;
    els.board.classList.remove("busy");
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

  state.currentGame = match.game;
  renderGamePicker();
  renderPlayers(match);
  renderStatus(match);
  renderBoard(match);
  renderMoves(match);
  renderHint(match);
  renderOverlay(match);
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

    chip.append(dot, label);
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
  if (match.state.kind === "heaps") {
    renderNim(match);
  } else {
    renderGrid(match);
  }
}

function renderGrid(match) {
  const { rows, cols, board } = match.state;
  const finished = match.status.type === "finished";
  const legal = match.legal_moves || [];

  els.board.className =
    "board grid " + (match.game === "connect_four" ? "c4" : "ttt");
  els.board.style.setProperty("--cols", cols);
  els.board.style.setProperty("--rows", rows);
  els.board.replaceChildren();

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
          !finished &&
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

        els.board.append(cell);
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

      const playable = !finished && playableCols.has(col + 1);
      cell.disabled = !playable;
      cell.setAttribute("aria-label", `Drop in column ${col + 1}`);

      if (playable) {
        cell.addEventListener("click", () =>
          postMove({ type: "drop", col: col + 1 })
        );
        cell.addEventListener("mouseenter", () =>
          highlightColumn(col + 1, true)
        );
        cell.addEventListener("mouseleave", () =>
          highlightColumn(col + 1, false)
        );
      }

      els.board.append(cell);
    }
  }
}

function renderNim(match) {
  const finished = match.status.type === "finished";
  const legal = match.legal_moves || [];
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

  els.board.className = "board heaps";
  els.board.replaceChildren();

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
      button.disabled = finished || !amounts.has(amount);
      if (!button.disabled) {
        button.addEventListener("click", () =>
          postMove({ type: "remove", heap: heapIndex, amount })
        );
      }
      buttons.append(button);
    }

    heap.append(head, tokens, buttons);
    els.board.append(heap);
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
/* Helpers                                                                    */
/* -------------------------------------------------------------------------- */

function statusText(match) {
  if (match.status.type === "finished") {
    const result = match.status.result;
    if (result === "draw") {
      return "Draw";
    }
    const winner = winnerFromResult(result);
    return winner ? `${prettyPlayer(winner)} wins` : result;
  }

  return `${prettyPlayer(match.status.player)} to move`;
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

function highlightColumn(col, on) {
  if (on) {
    els.board.classList.add("col-hover");
  } else {
    els.board.classList.remove("col-hover");
  }

  els.board
    .querySelectorAll(`.c4-cell[data-col="${col}"]`)
    .forEach((cell) => cell.classList.toggle("in-hover-col", on));
}

function toast(message) {
  els.toast.textContent = message;
  els.toast.classList.add("show");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => els.toast.classList.remove("show"), 4200);
}

document.addEventListener("DOMContentLoaded", init);
