CREATE DATABASE shop;
USE shop;

CREATE TABLE customers (
    id    INT PRIMARY KEY AUTO_INCREMENT,
    name  VARCHAR(100) NOT NULL,
    city  VARCHAR(50)
);

CREATE TABLE orders (
    id           INT PRIMARY KEY AUTO_INCREMENT,
    customer_id  INT NOT NULL,
    total        DECIMAL(10,2) NOT NULL,
    created      DATE NOT NULL,
    FOREIGN KEY (customer_id) REFERENCES customers(id)
);

INSERT INTO customers (name, city) VALUES
    ('Anna Nowak', 'Krakow'),
    ('Piotr Wisniewski', 'Tarnow'),
    ('Ewa Lewandowska', 'Krakow'),
    ('Marek Zielinski', 'Wieliczka'),
    ('Joanna Kaczmarek', 'Nowy Sacz'),
    ('Tomasz Szymanski', 'Krakow'),
    ('Katarzyna Wozniak', 'Bochnia'),
    ('Michal Dabrowski', 'Skawina');

INSERT INTO orders (customer_id, total, created) VALUES
    (1, 129.99, '2026-11-02'), (2, 45.50, '2026-11-03'), (3, 310.00, '2026-11-05'),
    (1, 18.90, '2026-11-07'), (4, 75.00, '2026-11-08'), (5, 220.40, '2026-11-10'),
    (6, 59.99, '2026-11-12'), (7, 14.50, '2026-11-13'), (8, 99.00, '2026-11-15'),
    (3, 42.00, '2026-11-17'), (2, 180.00, '2026-11-19'), (6, 23.70, '2026-11-20'),
    (1, 64.10, '2026-11-22'), (5, 12.99, '2026-11-24'), (4, 150.00, '2026-11-26'),
    (7, 89.90, '2026-11-28'), (8, 35.00, '2026-11-30'), (3, 270.00, '2026-12-01'),
    (2, 19.99, '2026-12-03'), (6, 49.50, '2026-12-04');
