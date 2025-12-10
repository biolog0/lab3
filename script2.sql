-- Data Vault для сезонных поставок (PostgreSQL)
-- Запускать как один скрипт. Создаёт схему seasonal_wholesale_dv.

-- ========== Подготовка ==========
DROP SCHEMA IF EXISTS seasonal_wholesale_dv CASCADE;
CREATE SCHEMA seasonal_wholesale_dv;
SET search_path = seasonal_wholesale_dv, public;

-- Вспомогательные функции
CREATE OR REPLACE FUNCTION dv_md5(p text) RETURNS char(32)
LANGUAGE sql IMMUTABLE AS $$ SELECT md5(p)::char(32) $$;

CREATE OR REPLACE FUNCTION nvl_txt(p text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$ SELECT coalesce(p,'') $$;

-- ========== HUBS ==========
-- hub_supplier
CREATE TABLE hub_supplier (
  bk_supplier_code text NOT NULL,          -- бизнес-ключ поставщика (например, код или ИНН)
  hk_supplier      char(32) NOT NULL,      -- md5(bk)
  load_dts         timestamptz NOT NULL DEFAULT now(),
  record_source    text NOT NULL,
  CONSTRAINT pk_hub_supplier PRIMARY KEY (hk_supplier),
  CONSTRAINT uq_bk_hub_supplier UNIQUE (bk_supplier_code)
);
CREATE OR REPLACE FUNCTION trg_hub_supplier_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_supplier := dv_md5(nvl_txt(NEW.bk_supplier_code));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_hub_supplier_hk BEFORE INSERT OR UPDATE OF bk_supplier_code ON hub_supplier
FOR EACH ROW EXECUTE FUNCTION trg_hub_supplier_hk();

-- hub_product
CREATE TABLE hub_product (
  bk_sku      text NOT NULL, 
  hk_product  char(32) NOT NULL,
  load_dts    timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  CONSTRAINT pk_hub_product PRIMARY KEY (hk_product),
  CONSTRAINT uq_bk_hub_product UNIQUE (bk_sku)
);
CREATE OR REPLACE FUNCTION trg_hub_product_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_product := dv_md5(nvl_txt(NEW.bk_sku));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_hub_product_hk BEFORE INSERT OR UPDATE OF bk_sku ON hub_product
FOR EACH ROW EXECUTE FUNCTION trg_hub_product_hk();

-- hub_po (purchase order)
CREATE TABLE hub_po (
  bk_po_number text NOT NULL,
  hk_po        char(32) NOT NULL,
  load_dts     timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  CONSTRAINT pk_hub_po PRIMARY KEY (hk_po),
  CONSTRAINT uq_bk_hub_po UNIQUE (bk_po_number)
);
CREATE OR REPLACE FUNCTION trg_hub_po_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_po := dv_md5(nvl_txt(NEW.bk_po_number));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_hub_po_hk BEFORE INSERT OR UPDATE OF bk_po_number ON hub_po
FOR EACH ROW EXECUTE FUNCTION trg_hub_po_hk();

-- hub_shipment
CREATE TABLE hub_shipment (
  bk_shipment_no text NOT NULL,
  hk_shipment    char(32) NOT NULL,
  load_dts       timestamptz NOT NULL DEFAULT now(),
  record_source  text NOT NULL,
  CONSTRAINT pk_hub_shipment PRIMARY KEY (hk_shipment),
  CONSTRAINT uq_bk_hub_shipment UNIQUE (bk_shipment_no)
);
CREATE OR REPLACE FUNCTION trg_hub_shipment_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_shipment := dv_md5(nvl_txt(NEW.bk_shipment_no));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_hub_shipment_hk BEFORE INSERT OR UPDATE OF bk_shipment_no ON hub_shipment
FOR EACH ROW EXECUTE FUNCTION trg_hub_shipment_hk();

-- hub_warehouse
CREATE TABLE hub_warehouse (
  bk_warehouse_code text NOT NULL,
  hk_warehouse      char(32) NOT NULL,
  load_dts          timestamptz NOT NULL DEFAULT now(),
  record_source     text NOT NULL,
  CONSTRAINT pk_hub_warehouse PRIMARY KEY (hk_warehouse),
  CONSTRAINT uq_bk_hub_warehouse UNIQUE (bk_warehouse_code)
);
CREATE OR REPLACE FUNCTION trg_hub_warehouse_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_warehouse := dv_md5(nvl_txt(NEW.bk_warehouse_code));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_hub_warehouse_hk BEFORE INSERT OR UPDATE OF bk_warehouse_code ON hub_warehouse
FOR EACH ROW EXECUTE FUNCTION trg_hub_warehouse_hk();

-- ========== LINKS ==========
-- l_po_supplier (PO <-> Supplier)
CREATE TABLE l_po_supplier (
  hk_link_ps char(32) NOT NULL,
  hk_po      char(32) NOT NULL REFERENCES hub_po(hk_po),
  hk_supplier char(32) NOT NULL REFERENCES hub_supplier(hk_supplier),
  load_dts   timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  CONSTRAINT pk_l_po_supplier PRIMARY KEY (hk_link_ps),
  CONSTRAINT uq_l_po_supplier UNIQUE (hk_po, hk_supplier)
);
CREATE OR REPLACE FUNCTION trg_l_ps_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_link_ps := dv_md5(nvl_txt(NEW.hk_po) || '|' || nvl_txt(NEW.hk_supplier));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_l_ps_hk BEFORE INSERT OR UPDATE OF hk_po, hk_supplier ON l_po_supplier
FOR EACH ROW EXECUTE FUNCTION trg_l_ps_hk();

-- l_po_product (PO <-> Product) — связь для позиций заказа
CREATE TABLE l_po_product (
  hk_link_pp char(32) NOT NULL,
  hk_po      char(32) NOT NULL REFERENCES hub_po(hk_po),
  hk_product char(32) NOT NULL REFERENCES hub_product(hk_product),
  load_dts   timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  CONSTRAINT pk_l_po_product PRIMARY KEY (hk_link_pp),
  CONSTRAINT uq_l_po_product UNIQUE (hk_po, hk_product)
);
CREATE OR REPLACE FUNCTION trg_l_pp_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_link_pp := dv_md5(nvl_txt(NEW.hk_po) || '|' || nvl_txt(NEW.hk_product));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_l_pp_hk BEFORE INSERT OR UPDATE OF hk_po, hk_product ON l_po_product
FOR EACH ROW EXECUTE FUNCTION trg_l_pp_hk();

-- l_shipment_po (Shipment <-> PO)
CREATE TABLE l_shipment_po (
  hk_link_sp char(32) NOT NULL,
  hk_shipment char(32) NOT NULL REFERENCES hub_shipment(hk_shipment),
  hk_po       char(32) NOT NULL REFERENCES hub_po(hk_po),
  load_dts    timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  CONSTRAINT pk_l_shipment_po PRIMARY KEY (hk_link_sp),
  CONSTRAINT uq_l_shipment_po UNIQUE (hk_shipment, hk_po)
);
CREATE OR REPLACE FUNCTION trg_l_sp_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_link_sp := dv_md5(nvl_txt(NEW.hk_shipment) || '|' || nvl_txt(NEW.hk_po));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_l_sp_hk BEFORE INSERT OR UPDATE OF hk_shipment, hk_po ON l_shipment_po
FOR EACH ROW EXECUTE FUNCTION trg_l_sp_hk();

-- l_shipment_product (Shipment <-> Product)
CREATE TABLE l_shipment_product (
  hk_link_spi char(32) NOT NULL,
  hk_shipment char(32) NOT NULL REFERENCES hub_shipment(hk_shipment),
  hk_product  char(32) NOT NULL REFERENCES hub_product(hk_product),
  load_dts    timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  CONSTRAINT pk_l_shipment_product PRIMARY KEY (hk_link_spi),
  CONSTRAINT uq_l_shipment_product UNIQUE (hk_shipment, hk_product)
);
CREATE OR REPLACE FUNCTION trg_l_spi_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_link_spi := dv_md5(nvl_txt(NEW.hk_shipment) || '|' || nvl_txt(NEW.hk_product));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_l_spi_hk BEFORE INSERT OR UPDATE OF hk_shipment, hk_product ON l_shipment_product
FOR EACH ROW EXECUTE FUNCTION trg_l_spi_hk();

-- l_inventory_ilp (Warehouse <-> Product) — связь для запасов по локациям
CREATE TABLE l_inventory_ilp (
  hk_link_ilp char(32) NOT NULL,
  hk_warehouse char(32) NOT NULL REFERENCES hub_warehouse(hk_warehouse),
  hk_product   char(32) NOT NULL REFERENCES hub_product(hk_product),
  load_dts     timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  CONSTRAINT pk_l_inventory_ilp PRIMARY KEY (hk_link_ilp),
  CONSTRAINT uq_l_inventory_ilp UNIQUE (hk_warehouse, hk_product)
);
CREATE OR REPLACE FUNCTION trg_l_ilp_hk() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hk_link_ilp := dv_md5(nvl_txt(NEW.hk_warehouse) || '|' || nvl_txt(NEW.hk_product));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_l_ilp_hk BEFORE INSERT OR UPDATE OF hk_warehouse, hk_product ON l_inventory_ilp
FOR EACH ROW EXECUTE FUNCTION trg_l_ilp_hk();

-- ========== SATELLITES ==========
-- s_supplier
CREATE TABLE s_supplier (
  hk_supplier char(32) NOT NULL REFERENCES hub_supplier(hk_supplier),
  load_dts    timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  name        text,
  contact_phone text,
  email       text,
  address     text,
  hashdiff    char(32) NOT NULL,
  CONSTRAINT pk_s_supplier PRIMARY KEY (hk_supplier, load_dts)
);
CREATE OR REPLACE FUNCTION trg_s_supplier_hash() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hashdiff := dv_md5(
    nvl_txt(NEW.name) || '|' || nvl_txt(NEW.contact_phone) || '|' || nvl_txt(NEW.email) || '|' || nvl_txt(NEW.address)
  );
  RETURN NEW;
END $$;
CREATE TRIGGER bi_s_supplier_hash BEFORE INSERT OR UPDATE OF name,contact_phone,email,address ON s_supplier
FOR EACH ROW EXECUTE FUNCTION trg_s_supplier_hash();

-- s_product
CREATE TABLE s_product (
  hk_product char(32) NOT NULL REFERENCES hub_product(hk_product),
  load_dts   timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  name       text,
  category   text,
  season_code text,
  brand      text,
  size_label text,
  weight_kg  numeric(6,3),
  hashdiff   char(32) NOT NULL,
  CONSTRAINT pk_s_product PRIMARY KEY (hk_product, load_dts)
);
CREATE OR REPLACE FUNCTION trg_s_product_hash() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hashdiff := dv_md5(
    nvl_txt(NEW.name) || '|' || nvl_txt(NEW.category) || '|' || nvl_txt(NEW.season_code) || '|' ||
    nvl_txt(NEW.brand) || '|' || nvl_txt(NEW.size_label) || '|' || nvl_txt(COALESCE(NEW.weight_kg::text,''))
  );
  RETURN NEW;
END $$;
CREATE TRIGGER bi_s_product_hash BEFORE INSERT OR UPDATE OF name,category,season_code,brand,size_label,weight_kg ON s_product
FOR EACH ROW EXECUTE FUNCTION trg_s_product_hash();

-- s_po (атрибуты заказа)
CREATE TABLE s_po (
  hk_po char(32) NOT NULL REFERENCES hub_po(hk_po),
  load_dts timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  order_date date,
  expected_date date,
  status text,
  total_amount numeric(14,2),
  hashdiff char(32) NOT NULL,
  CONSTRAINT pk_s_po PRIMARY KEY (hk_po, load_dts)
);
CREATE OR REPLACE FUNCTION trg_s_po_hash() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hashdiff := dv_md5(
    nvl_txt(to_char(NEW.order_date,'YYYY-MM-DD')) || '|' || nvl_txt(to_char(NEW.expected_date,'YYYY-MM-DD')) || '|' ||
    nvl_txt(NEW.status) || '|' || nvl_txt(COALESCE(NEW.total_amount::text,''))
  );
  RETURN NEW;
END $$;
CREATE TRIGGER bi_s_po_hash BEFORE INSERT OR UPDATE OF order_date,expected_date,status,total_amount ON s_po
FOR EACH ROW EXECUTE FUNCTION trg_s_po_hash();

-- s_po_item (саттеллит на link PO-Product) — qty и price для позиции
CREATE TABLE s_po_item (
  hk_link_pp char(32) NOT NULL REFERENCES l_po_product(hk_link_pp),
  load_dts timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  qty numeric(14,3),
  price_unit numeric(14,2),
  hashdiff char(32) NOT NULL,
  CONSTRAINT pk_s_po_item PRIMARY KEY (hk_link_pp, load_dts)
);
CREATE OR REPLACE FUNCTION trg_s_po_item_hash() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hashdiff := dv_md5(nvl_txt(COALESCE(NEW.qty::text,'')) || '|' || nvl_txt(COALESCE(NEW.price_unit::text,'')));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_s_po_item_hash BEFORE INSERT OR UPDATE OF qty,price_unit ON s_po_item
FOR EACH ROW EXECUTE FUNCTION trg_s_po_item_hash();

-- s_shipment
CREATE TABLE s_shipment (
  hk_shipment char(32) NOT NULL REFERENCES hub_shipment(hk_shipment),
  load_dts timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  shipment_date timestamptz,
  tracking_no text,
  carrier     text,
  received_at timestamptz,
  hashdiff    char(32) NOT NULL,
  CONSTRAINT pk_s_shipment PRIMARY KEY (hk_shipment, load_dts)
);
CREATE OR REPLACE FUNCTION trg_s_shipment_hash() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hashdiff := dv_md5(
    nvl_txt(to_char(NEW.shipment_date,'YYYY-MM-DD HH24:MI:SSOF')) || '|' || nvl_txt(NEW.tracking_no) || '|' ||
    nvl_txt(NEW.carrier) || '|' || nvl_txt(to_char(NEW.received_at,'YYYY-MM-DD HH24:MI:SSOF'))
  );
  RETURN NEW;
END $$;
CREATE TRIGGER bi_s_shipment_hash BEFORE INSERT OR UPDATE OF shipment_date,tracking_no,carrier,received_at ON s_shipment
FOR EACH ROW EXECUTE FUNCTION trg_s_shipment_hash();

-- s_shipment_item (саттеллит на link shipment-product) — количество, lot
CREATE TABLE s_shipment_item (
  hk_link_spi char(32) NOT NULL REFERENCES l_shipment_product(hk_link_spi),
  load_dts timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  qty_received numeric(14,3),
  lot_no text,
  hashdiff char(32) NOT NULL,
  CONSTRAINT pk_s_shipment_item PRIMARY KEY (hk_link_spi, load_dts)
);
CREATE OR REPLACE FUNCTION trg_s_shipment_item_hash() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hashdiff := dv_md5(nvl_txt(COALESCE(NEW.qty_received::text,'')) || '|' || nvl_txt(NEW.lot_no));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_s_shipment_item_hash BEFORE INSERT OR UPDATE OF qty_received,lot_no ON s_shipment_item
FOR EACH ROW EXECUTE FUNCTION trg_s_shipment_item_hash();

-- s_inventory_tx (саттеллит на link warehouse-product) — журнал операций по складу
CREATE TABLE s_inventory_tx (
  hk_link_ilp char(32) NOT NULL REFERENCES l_inventory_ilp(hk_link_ilp),
  load_dts timestamptz NOT NULL DEFAULT now(),
  record_source text NOT NULL,
  tx_type text,            -- receipt, transfer, sale, adjustment...
  qty numeric(14,3),
  ref_no text,
  hashdiff char(32) NOT NULL,
  CONSTRAINT pk_s_inventory_tx PRIMARY KEY (hk_link_ilp, load_dts)
);
CREATE OR REPLACE FUNCTION trg_s_inventory_tx_hash() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.hashdiff := dv_md5(nvl_txt(NEW.tx_type) || '|' || nvl_txt(COALESCE(NEW.qty::text,'')) || '|' || nvl_txt(NEW.ref_no));
  RETURN NEW;
END $$;
CREATE TRIGGER bi_s_inventory_tx_hash BEFORE INSERT OR UPDATE OF tx_type,qty,ref_no ON s_inventory_tx
FOR EACH ROW EXECUTE FUNCTION trg_s_inventory_tx_hash();

-- ========== Индексы (рекомендации) ==========
CREATE INDEX idx_hub_product_bk ON hub_product(bk_sku);
CREATE INDEX idx_hub_supplier_bk ON hub_supplier(bk_supplier_code);
CREATE INDEX idx_s_product_load ON s_product(load_dts DESC);
CREATE INDEX idx_s_po_load ON s_po(load_dts DESC);
CREATE INDEX idx_s_inventory_tx_load ON s_inventory_tx(load_dts DESC);

-- Скрипт завершён
