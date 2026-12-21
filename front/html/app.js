// Фронт онлайн-кинотеатра. Все запросы идут через gateway:
//   /api/catalog/...  -> сервис catalog
//   /api/booking/...  -> сервис booking

const $ = (id) => document.getElementById(id);

let currentSession = null;   // выбранный сеанс
let seatMap = null;
let selectedSeat = null;     // выбранное место {row, seat}

// ---------- общие функции ----------

// Запрос к API. При ошибке бросает исключение с понятным текстом.
async function api(method, url, body) {
  let response;
  try {
    response = await fetch(url, {
      method,
      headers: { "Content-Type": "application/json", ...(token ? {Authorization: token} : {}) },
      body: body ? JSON.stringify(body) : undefined,
    });
  } catch (e) {
    throw new Error("Нет связи с сервером");
  }
  let data = null;
  try { data = await response.json(); } catch (e) { /* ответ не JSON */ }
  if (!response.ok) {
    const detail = data && data.detail ? data.detail : "сервис недоступен";
    if (response.status === 429) throw new Error("Лимит запросов. Повторите через минуту.");
    throw new Error(`Ошибка ${response.status}: ${detail}`);
  }
  return data;
}

function showMessage(text, isError) {
  const box = $("message");
  box.textContent = text;
  box.className = isError ? "error" : "ok";
  box.hidden = false;
}

function formatTime(iso) {
  return new Date(iso).toLocaleString("ru-RU", {
    day: "numeric", month: "long", hour: "2-digit", minute: "2-digit",
  });
}

// ---------- сеансы ----------

async function loadSessions() {
  try {
    const sessions = await api("GET", "/api/catalog/sessions");
    $("sessions").innerHTML = "";
    for (const s of sessions) {
      const card = document.createElement("div");
      card.className = "card" + (currentSession && currentSession.id === s.id ? " active" : "");
      card.innerHTML = `
        <h3></h3>
        <p>${s.genre}, ${s.duration_min} мин</p>
        <p>${formatTime(s.starts_at)} · ${s.hall} · ${s.price} ₽</p>
        <button>Выбрать места</button>`;
      card.querySelector("h3").textContent = s.movie;
      card.querySelector("button").onclick = () => { selectSession(s); card.classList.add("active"); };
      $("sessions").appendChild(card);
    }
  } catch (e) {
    showMessage("Не удалось загрузить сеансы. " + e.message, true);
  }
}

function selectSession(s) {
  currentSession = s;
  selectedSeat = null;
  $("seats-section").hidden = false;
  $("seats-title").textContent = `${s.movie} — ${formatTime(s.starts_at)}, ${s.hall}`;
  document.querySelectorAll(".card").forEach((el) => el.classList.remove("active"));
  $("seats").replaceChildren();
  $("book-btn").disabled = true;
  seatMap = null;
  loadSeats();
}

// ---------- схема мест ----------

async function loadSeats() {
  if (!currentSession) return;
  let data;
  try {
    data = await api("GET", `/api/booking/sessions/${currentSession.id}/seats`);
  } catch (e) {
    showMessage("Не удалось загрузить схему мест. " + e.message, true);
    return;
  }

  if (currentSession.id !== data.session_id) return;
  seatMap = data;
  renderSeats(data);
}

function renderSeats(data) {
  // Занятые места: "ряд:место" -> статус
  const taken = {};
  for (const t of data.taken) taken[`${t.row}:${t.seat}`] = t.status;

  const box = $("seats");
  box.innerHTML = "";
  for (let r = 1; r <= data.rows; r++) {
    const row = document.createElement("div");
    row.className = "row";
    row.innerHTML = `<span class="row-label">Ряд ${r}</span>`;
    for (let n = 1; n <= data.seats_per_row; n++) {
      const btn = document.createElement("button");
      const status = taken[`${r}:${n}`];
      const isSelected = selectedSeat && selectedSeat.row === r && selectedSeat.seat === n;
      btn.textContent = n;
      btn.className = "seat " + (status || (isSelected ? "selected" : "free"));
      btn.disabled = Boolean(status);
      btn.onclick = () => { selectedSeat = { row: r, seat: n }; renderSeats(data); };
      row.appendChild(btn);
    }
    box.appendChild(row);
  }
  $("book-btn").disabled = !selectedSeat;
  $("book-btn").textContent = selectedSeat
    ? `Забронировать: ряд ${selectedSeat.row}, место ${selectedSeat.seat}`
    : "Забронировать";
}

// ---------- бронь, оплата, отмена ----------

async function book() {
  const name = $("name").value.trim();
  if (!name || !token) {
    showMessage("Введите имя и войдите", true);
    return;
  }
  try {
    $("book-btn").disabled = true;
    const b = await api("POST", "/api/booking/bookings", {
      session_id: currentSession.id,
      row: selectedSeat.row,
      seat: selectedSeat.seat,
      customer_name: name,
    });
    if (seatMap?.session_id === b.session_id) {
      seatMap.taken.push({row: b.row_num, seat: b.seat_num, status: b.status});
      selectedSeat = null;
      renderSeats(seatMap);
    }
    showMessage(`Место забронировано (бронь № ${b.id}). Оплатите в течение 10 минут.`);
  } catch (e) {
    showMessage("Не удалось забронировать. " + e.message, true);
  }
  selectedSeat = null;
  $("book-btn").disabled = true;
  await loadBookings();
}

async function pay(id) {
  try {
    await api("POST", `/api/booking/bookings/${id}/pay`);
    showMessage(`Бронь № ${id} оплачена. Билет появится через пару секунд.`);
  } catch (e) {
    showMessage("Не удалось оплатить. " + e.message, true);
  }
  setTimeout(loadBookings, 1500);
}

async function cancel(id) {
  try {
    await api("DELETE", `/api/booking/bookings/${id}`);
    showMessage(`Бронь № ${id} отменена.`);
  } catch (e) {
    showMessage("Не удалось отменить. " + e.message, true);
  }
  await loadBookings();
}

// ---------- мои брони и билеты ----------

async function loadBookings() {
  const body = $("bookings");
  if (!token) { body.innerHTML = ""; $("no-bookings").hidden = false; return; }

  let list;
  try {
    list = await api("GET", "/api/booking/bookings");
  } catch (e) {
    showMessage(e.message, true); return;
  }
  if (seatMap) {
    seatMap.taken = seatMap.taken.filter(t => !t.mine);
    for (const b of list.filter(b => b.session_id === seatMap.session_id)) {
      seatMap.taken = seatMap.taken.filter(t => t.row !== b.row_num || t.seat !== b.seat_num);
      seatMap.taken.push({row: b.row_num, seat: b.seat_num, status: b.status, mine: true});
    }
    renderSeats(seatMap);
  }
  $("no-bookings").hidden = list.length > 0;
  body.innerHTML = "";
  for (const b of list) {
    const tr = document.createElement("tr");
    const cell = (text) => { const td = document.createElement("td"); td.textContent = text; tr.appendChild(td); return td; };
    cell(b.id);
    cell(b.movie);
    cell(formatTime(b.starts_at));
    cell(b.hall);
    cell(`${b.row_num} / ${b.seat_num}`);

    if (b.status === "paid") {
      cell("оплачено");
      const ticket = cell("");
      const actions = cell("");
      if (b.ticket_code) {
        ticket.appendChild(document.createElement("code")).textContent = b.ticket_code;
      } else {
        // Событие ещё не обработано notifier (или брокер был недоступен)
        ticket.textContent = "оформляется…";
        addButton(actions, "Запросить билет ещё раз", () => pay(b.id), true);
      }
    } else {
      const min = Math.floor(b.expires_in / 60), sec = b.expires_in % 60;
      cell(`бронь, осталось ${min}:${String(sec).padStart(2, "0")}`);
      cell("—");
      const actions = cell("");
      addButton(actions, "Оплатить", () => pay(b.id));
      addButton(actions, "Отменить", () => cancel(b.id), true);
    }
    body.appendChild(tr);
  }
}

function addButton(parent, text, onclick, secondary) {
  const btn = document.createElement("button");
  btn.textContent = text;
  if (secondary) btn.className = "secondary";
  btn.onclick = onclick;
  parent.appendChild(btn);
}

// ---------- запуск ----------

$("reload").onclick = loadBookings;


let token = "";
let registering = false;
$("signup").onclick = () => {
  registering = !registering;
  $("hint").hidden = !registering;
  $("signup").textContent = registering ? "Назад ко входу" : "Регистрация";
  $("login").textContent = registering ? "Создать аккаунт" : "Войти";
  $("password").autocomplete = registering ? "new-password" : "current-password";
  $("message").hidden = true;
  $("email").focus();
};
$("login").onclick = async () => {
  const email = $("email").value.trim().toLowerCase();
  const password = $("password").value;
  if (!email || !$("email").checkValidity() || !password) return showMessage("Укажите e-mail и пароль", true);
  if (!/^[!-~]+$/.test(password) || (registering && (password.length < 12 || password.length > 128)))
    return showMessage("Проверьте пароль. При регистрации нужно 12–128 символов ASCII без пробелов.", true);
  $("signup").disabled = $("login").disabled = $("email").disabled = $("password").disabled = true;
  try {
    const credentials = "Basic " + btoa(email + ":" + password);
    token = registering ? "" : credentials;
    const me = registering ? await api("POST", "/api/booking/register", {email, password})
                           : await api("GET", "/api/booking/me");
    token = credentials;
    $("email").value = me.email;
    $("signup").hidden = $("hint").hidden = true;
    $("password").value = "";
    $("password").hidden = $("login").hidden = true;
    $("logout").hidden = false;
    $("admin").hidden = me.role !== "admin";
    showMessage("Вы вошли как " + me.email + " (" + me.role + ")");
    $("reload").hidden = me.role === "viewer";
  } catch (e) {
    token = "";
    $("signup").disabled = $("login").disabled = $("email").disabled = $("password").disabled = false;
    showMessage(e.message, true);
  }
};
$("logout").onclick = () => location.reload();
$("save").onclick = async () => {
  try {
    const user = await api("POST", "/api/booking/users", {
      email: $("account").value, password: $("secret").value, role: $("role").value
    });
    $("secret").value = "";
    showMessage(user.email + " · " + user.role);
  } catch (e) { showMessage(e.message, true); }
};
$("book-btn").onclick = book;
loadSessions();
