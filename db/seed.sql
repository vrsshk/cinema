-- Тестовые данные: фильмы, залы и сеансы на ближайшие дни.

INSERT INTO movies (title, genre, duration_min) VALUES
    ('Сталкер',                  'фантастика', 163),
    ('Иван Васильевич меняет профессию', 'комедия', 93),
    ('Москва слезам не верит',   'драма',      150),
    ('Операция «Ы»',             'комедия',    95);

INSERT INTO halls (name, rows_count, seats_per_row) VALUES
    ('Большой зал', 8, 12),
    ('Малый зал',   5, 8);

-- Время сеансов считаем от текущей даты, чтобы данные не устаревали
INSERT INTO sessions (movie_id, hall_id, starts_at, price) VALUES
    (1, 1, date_trunc('day', now()) + interval '1 day 18 hours', 450),
    (2, 2, date_trunc('day', now()) + interval '1 day 19 hours', 350),
    (3, 1, date_trunc('day', now()) + interval '1 day 21 hours 30 minutes', 500),
    (4, 2, date_trunc('day', now()) + interval '2 days 12 hours', 300),
    (1, 2, date_trunc('day', now()) + interval '2 days 20 hours', 400),
    (2, 1, date_trunc('day', now()) + interval '3 days 17 hours', 450);
