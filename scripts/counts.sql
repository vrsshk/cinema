-- Сколько строк в каждой таблице (для сравнения до и после восстановления)
SELECT 'movies' AS table, count(*) FROM movies
UNION ALL SELECT 'halls', count(*) FROM halls
UNION ALL SELECT 'sessions', count(*) FROM sessions
UNION ALL SELECT 'bookings', count(*) FROM bookings
UNION ALL SELECT 'tickets', count(*) FROM tickets
UNION ALL SELECT 'cinema_users', count(*) FROM cinema_users;
