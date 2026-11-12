// Фронт онлайн-кинотеатра. Все запросы идут через gateway:
//   /api/catalog/...  -> сервис catalog
//   /api/booking/...  -> сервис booking

const $ = (id) => document.getElementById(id);

let currentSession = null;   // выбранный сеанс
let selectedSeat = null;     // выбранное место {row, seat}

// ---------- общие функции ----------

// Запрос к API. При ошибке бросает исключение с понятным текстом.
async function api(method, url, body) {
  let response;
  try {
    response = await fetch(url, {
      method,
      headers: body ? { "Content-Type": "application/json" } : {},
      body: body ? JSON.stringify(body) : undefined,
    });
  } catch (e) {
    throw new Error("Нет связи с сервером");
  }
  let data = null;
  try { data = await response.json(); } catch (e) { /* ответ не JSON */ }
  if (!response.ok) {
    const detail = data && data.detail ? data.detail : "сервис недоступен";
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
      card.querySelector("button").onclick = () => selectSession(s);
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
  loadSessions();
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
      btn.onclick = () => { selectedSeat = { row: r, seat: n }; loadSeats(); };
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
  const email = $("email").value.trim();
  if (!name || !email) {
    showMessage("Введите имя и e-mail в правом верхнем углу", true);
    return;
  }
  try {
    const b = await api("POST", "/api/booking/bookings", {
      session_id: currentSession.id,
      row: selectedSeat.row,
      seat: selectedSeat.seat,
      customer_name: name,
      customer_email: email,
    });
    showMessage(`Место забронировано (бронь № ${b.id}). Оплатите в течение 10 минут.`);
  } catch (e) {
    showMessage("Не удалось забронировать. " + e.message, true);
  }
  selectedSeat = null;
  refresh();
}

async function pay(id) {
  try {
    await api("POST", `/api/booking/bookings/${id}/pay`);
    showMessage(`Бронь № ${id} оплачена. Билет появится через пару секунд.`);
  } catch (e) {
    showMessage("Не удалось оплатить. " + e.message, true);
  }
  refresh();
}

async function cancel(id) {
  try {
    await api("DELETE", `/api/booking/bookings/${id}`);
    showMessage(`Бронь № ${id} отменена.`);
  } catch (e) {
    showMessage("Не удалось отменить. " + e.message, true);
  }
  refresh();
}

// ---------- мои брони и билеты ----------

async function loadBookings() {
  const email = $("email").value.trim();
  const body = $("bookings");
  if (!email) { body.innerHTML = ""; $("no-bookings").hidden = false; return; }

  let list;
  try {
    list = await api("GET", "/api/booking/bookings?email=" + encodeURIComponent(email));
  } catch (e) {
    return;  // ошибка уже видна по другим действиям; не затираем сообщение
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
        ticket.innerHTML = `<code>${b.ticket_code}</code>`;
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

// ---------- состояние сервисов ----------

async function loadServices() {
  const urls = {
    gateway: "/hello",
    front: "/front/hello",
    catalog: "/api/catalog/hello",
    booking: "/api/booking/hello",
    notifier: "/api/notifier/hello",
  };
  $("services").innerHTML = "";
  for (const [name, url] of Object.entries(urls)) {
    const li = document.createElement("li");
    try {
      const data = await api("GET", url);
      li.textContent = `${name}: ${data.message}`;
    } catch (e) {
      li.textContent = `${name}: не отвечает`;
      li.className = "down";
    }
    $("services").appendChild(li);
  }
}

// ---------- запуск ----------

function refresh() {
  loadSeats();
  loadBookings();
}

// Имя и e-mail запоминаем в браузере (авторизации в учебном проекте нет)
for (const id of ["name", "email"]) {
  $(id).value = localStorage.getItem(id) || "";
  $(id).onchange = () => { localStorage.setItem(id, $(id).value.trim()); loadBookings(); };
}
$("book-btn").onclick = book;

loadSessions();
loadBookings();
loadServices();
setInterval(refresh, 5000);   // схема мест и билеты обновляются сами
