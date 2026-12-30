-- Flyway makes the table at the first start; Hibernate only checks that it fits the entity
create table account (id varchar(10) primary key, owner varchar(40) not null, balance numeric(12,2) not null, internal_note varchar(200));
insert into account values ('A1', 'maya', 100, 'checked by fraud team in May'), ('B2', 'leo', 20, null);
