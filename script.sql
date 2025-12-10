-- 3NF: Схема для сезонных поставок (Postgres)
-- Сценарий: создаём отдельную схему seasonal_wholesale_3nf
DROP SCHEMA IF EXISTS seasonal_wholesale_3nf CASCADE;
CREATE SCHEMA seasonal_wholesale_3nf;
SET search_path = seasonal_wholesale_3nf, public;

-- === Типы и домены ===
CREATE TYPE po_status AS ENUM ('draft','placed','shipped','closed','cancelled');
CREATE TYPE tx_type AS ENUM ('receipt','sale','transfer','adjustment');
CREATE DOMAIN money_amount AS numeric(14,2) CHECK (VALUE >= 0);

-- === Справочники ===
-- Поставщики
CREATE TABLE suppliers (
  supplier_id   bigserial PRIMARY KEY,
  name          text NOT NULL,
  inn           text UNIQUE,
  contact_phone text,
  email         text,
  address       text,
  created_at    timestamptz NOT NULL DEFAULT now()
);

-- Сезоны (важно для сезонных товаров)
CREATE TABLE seasons (
  season_code   text PRIMARY KEY,
  season_name   text NOT NULL,
  start_date    date NOT NULL,
  end_date      date NOT NULL
);

-- Товары (SKU — бизнес-ключ)
CREATE TABLE products (
  product_id    bigserial PRIMARY KEY,
  sku           text NOT NULL UNIQUE,     -- бизнес-ключ
  name          text NOT NULL,
  category      text,
  season_code   text REFERENCES seasons(season_code),
  unit          text,
  brand         text,
  size_label    text,
  weight_kg     numeric(6,3),
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_products_season ON products(season_code);

-- Склады
CREATE TABLE warehouses (
  warehouse_id  bigserial PRIMARY KEY,
  code          text NOT NULL UNIQUE,     -- код склада (бизнес-идентификатор)
  name          text NOT NULL,
  address       text,
  manager_id    bigint                    -- можно связать с employees
);

-- Сотрудники / пользователи
CREATE TABLE employees (
  employee_id bigserial PRIMARY KEY,
  full_name   text NOT NULL,
  role        text,
  phone       text,
  email       text
);

-- === Заказы поставщикам (header) ===
CREATE TABLE purchase_orders (
  po_id         bigserial PRIMARY KEY,
  po_number     text NOT NULL UNIQUE,     -- бизнес-ключ заказа
  supplier_id   bigint NOT NULL REFERENCES suppliers(supplier_id),
  order_date    date NOT NULL,
  expected_date date,
  status        po_status NOT NULL DEFAULT 'draft',
  created_by    bigint REFERENCES employees(employee_id),
  total_amount  money_amount,
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_po_supplier ON purchase_orders(supplier_id);

-- Позиции заказа (фиксация цены в момент заказа)
CREATE TABLE po_items (
  po_item_id  bigserial PRIMARY KEY,
  po_id       bigint NOT NULL REFERENCES purchase_orders(po_id) ON DELETE CASCADE,
  product_id  bigint NOT NULL REFERENCES products(product_id),
  qty         numeric(12,3) NOT NULL CHECK (qty > 0),
  price_unit  money_amount NOT NULL,
  line_amount money_amount GENERATED ALWAYS AS (qty * price_unit) STORED
);
CREATE UNIQUE INDEX uq_po_product_line ON po_items(po_id, product_id);

-- === Поставки / Приёмки ===
CREATE TABLE shipments (
  shipment_id  bigserial PRIMARY KEY,
  po_id        bigint REFERENCES purchase_orders(po_id),
  shipment_date timestamptz,
  tracking_no  text,
  carrier      text,
  received_at  timestamptz
);
CREATE INDEX idx_shipments_po ON shipments(po_id);

CREATE TABLE shipment_items (
  shipment_item_id bigserial PRIMARY KEY,
  shipment_id      bigint NOT NULL REFERENCES shipments(shipment_id) ON DELETE CASCADE,
  product_id       bigint NOT NULL REFERENCES products(product_id),
  qty_received      numeric(12,3) NOT NULL CHECK (qty_received >= 0),
  lot_no           text
);
CREATE INDEX idx_shipment_items_product ON shipment_items(product_id);

-- === Инвентарь и транзакции ===
-- Таблица агрегированного состояния (для быстрой выдачи остатков)
CREATE TABLE inventory (
  inventory_id   bigserial PRIMARY KEY,
  warehouse_id   bigint NOT NULL REFERENCES warehouses(warehouse_id),
  product_id     bigint NOT NULL REFERENCES products(product_id),
  qty_on_hand    numeric(14,3) NOT NULL DEFAULT 0,
  last_update    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_inventory UNIQUE (warehouse_id, product_id)
);

-- Лог транзакций инвентаря (источник для перерасчёта и аудита)
CREATE TABLE inventory_tx (
  tx_id        bigserial PRIMARY KEY,
  inventory_id bigint NOT NULL REFERENCES inventory(inventory_id) ON DELETE CASCADE,
  tx_type      tx_type NOT NULL,
  qty          numeric(14,3) NOT NULL,
  tx_date      timestamptz NOT NULL DEFAULT now(),
  ref_no       text
);

-- === Дополнительно: соглашения по цене (опционально) ===
CREATE TABLE price_agreements (
  agreement_id bigserial PRIMARY KEY,
  supplier_id  bigint NOT NULL REFERENCES suppliers(supplier_id),
  product_id   bigint NOT NULL REFERENCES products(product_id),
  price        money_amount NOT NULL,
  valid_from   date NOT NULL,
  valid_to     date,
  CONSTRAINT uq_agreement_supplier_product UNIQUE (supplier_id, product_id, valid_from)
);
