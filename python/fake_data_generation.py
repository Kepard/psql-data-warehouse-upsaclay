import random
from datetime import date, timedelta
import pandas as pd
from faker import Faker
import csv # module csv pour l'écriture en streaming

# --- CONFIGURATION PRINCIPALE ---
NUM_CUSTOMERS = 20_000 #200_000 
NUM_STORES = 100 #100
NUM_EMPLOYEES_PER_STORE = 50 #75
NUM_PRODUCTS = 3_000 #5_000
NUM_TRANSACTIONS = 100_000 #1_000_000
NUM_SUPPLIERS = 300 #300


BUSINESS_START_DATE = date.fromisoformat('2020-06-20')
DATA_END_DATE = date.today()

LOCALES = [('it_IT', 'Italy'), ('fr_FR', 'France'), ('nl_NL', 'Nederlands'), ('pl_PL', 'Poland'), ('de_DE', 'Germany')]

# --- INITIALISATION GLOBALE ---
Faker.seed(42)
random.seed(42)

FAKER_INSTANCES = {locale[0]: Faker(locale[0]) for locale in LOCALES}
GLOBAL_LOCATION_DATA = {}

# --- FONCTIONS UTILITAIRES ---

def to_date_key(dt_object: date | None) -> int | None:
    if dt_object is None:
        return None

    # Check if the date is a valid object
    if isinstance(dt_object, date):
        return int(dt_object.strftime('%Y%m%d'))

    # Return None for any other case (e.g., empty string or invalid date)
    return None

def get_region_for_country(fake: Faker, country: str) -> str:
    if country in ['France', 'Poland']:
        return fake.region()
    if country == 'Nederlands':
        return fake.province()
    else:
        return fake.state()

def convert_date_columns_to_keys(df: pd.DataFrame, columns: list[str]) -> pd.DataFrame:
    for col in columns:
        df[f'{col}_key'] = df[col].apply(to_date_key)
    df.drop(columns=columns, inplace=True)
    return df

# --- 1. GÉNÉRATION DE LA DIMENSION DATE ---
def generate_dim_date(start_date: date, end_date: date) -> pd.DataFrame:
    dates_data = []
    current_date = start_date
    season_map = {
        1: 'Winter', 2: 'Winter', 3: 'Spring', 4: 'Spring', 5: 'Spring', 6: 'Summer',
        7: 'Summer', 8: 'Summer', 9: 'Autumn', 10: 'Autumn', 11: 'Autumn', 12: 'Winter'
    }

    while current_date <= end_date:
        dates_data.append({
            'date_key': to_date_key(current_date),
            'full_date': current_date,
            'year_number': current_date.year,
            'month_number': current_date.month,
            'month_name': current_date.strftime('%B'),
            'quarter_number': (current_date.month - 1) // 3 + 1,
            'day_of_week': (current_date.weekday() + 1) % 7, # Car samedi = 6, dimanche = 0 d'apres 03_sample_data.sql
            'is_weekend': current_date.weekday() in [0,6],
            'is_promotion_date': random.choice([True, False]),
            'week_of_year': current_date.isocalendar()[1],
            'day_of_year': current_date.timetuple().tm_yday,
            'season': season_map[current_date.month]
        })
        current_date += timedelta(days=1)

    return pd.DataFrame(dates_data)

df_date = generate_dim_date(BUSINESS_START_DATE, DATA_END_DATE)
df_date.to_csv("dim_date.csv", index=False)
print("dim_date.csv généré.")

# --- 2. GÉNÉRATION DES LOCATIONS, CLIENTS ET FOURNISSEURS ---
INCOME_LEVELS = ['<20,000', '20,000 - 60,000', '>60,000']
INCOME_WEIGHTS = [0.25, 0.50, 0.25]
SUPPLIER_TYPES = ['Manufacturer', 'Wholesaler', 'Distributor']
CONTACT_TITLES = ['Sales Manager', 'Account Representative', 'Marketing Manager']
CREDIT_RATINGS = ['A', 'B', 'C', 'D']

# écriture en streaming pour dim_location pour éviter de stocker 200k+ lignes en mémoire.
print("Génération de dim_location.csv...")
location_headers = ['location_business_key', 'country', 'region', 'postal_code', 'city', 'address', 'creation_date_key']
with open('dim_location.csv', 'w', newline='', encoding='utf-8') as f:
    writer = csv.DictWriter(f, fieldnames=location_headers)
    writer.writeheader()
    for i in range(1, NUM_STORES + NUM_SUPPLIERS + NUM_CUSTOMERS + 1):
        locale_code, country_name = random.choice(LOCALES)
        fake = FAKER_INSTANCES[locale_code]
        city_name = fake.city()

        GLOBAL_LOCATION_DATA[i] = {
            'country': country_name,
            'city': city_name
        }

        writer.writerow({
            'location_business_key': i,
            'country': country_name,
            'region': get_region_for_country(fake, country_name),
            'postal_code': fake.postcode(),
            'city': city_name,
            'address': fake.street_address(),
            'creation_date_key': fake.date_between(start_date=BUSINESS_START_DATE, end_date=DATA_END_DATE)
        })
print("dim_location.csv généré.")


# écriture en streaming pour dim_customer.
print("Génération de dim_customer.csv...")
potential_duplicates_data = [] # On ne stocke que les données des doublons potentiels en mémoire, pas tout.

customer_headers = [
    'customer_business_key', 'first_name', 'last_name','country', 'location_business_key', 'phone', 'email',
    'date_of_birth_key', 'gender', 'last_purchase_date_key', 'loyalty_program', 'loyalty_points',
    'signup_date_key', 'last_interaction_date_key', 'income_level'
]

with open('dim_customer.csv', 'w', newline='', encoding='utf-8') as f:
    writer = csv.DictWriter(f, fieldnames=customer_headers)
    writer.writeheader()

    for i in range(1, NUM_CUSTOMERS + 1):
        locale_code, country_name = random.choice(LOCALES)
        fake = FAKER_INSTANCES[locale_code]
        signup_date = fake.date_between(start_date=BUSINESS_START_DATE, end_date=DATA_END_DATE)
        last_purchase_date = fake.date_between(start_date=signup_date, end_date=DATA_END_DATE)
        loyalty_program = random.choice([True, False])
        customer_location_bk = NUM_STORES + NUM_SUPPLIERS + i
        location_info = GLOBAL_LOCATION_DATA[customer_location_bk]
        bad_first_name_formats = [f" {fake.first_name()} ",
                                  fake.first_name().lower(),
                                  fake.first_name().upper()]

        customer_row = {
            'customer_business_key': i,
            'first_name': random.choice(bad_first_name_formats) if random.random() < 0.1 else fake.first_name(),
            'last_name': fake.last_name(),
            'country': location_info['country'],
            'location_business_key': customer_location_bk,
            'phone': random.choice([None, "", fake.phone_number()]) if random.random() < 0.05 else fake.phone_number(),
            'email': fake.email().replace('@', '_at_') if random.random() < 0.02 else fake.email(),
            'date_of_birth_key': to_date_key(fake.date_of_birth(minimum_age=18, maximum_age=90)),
            'gender': random.choice(['M', 'F', 'm', 'f', 'Male', 'Female', 'Homme', 'Femme']) if random.random() < 0.15 else random.choice(['M', 'F']),
            'last_purchase_date_key': to_date_key(last_purchase_date),
            'loyalty_program': loyalty_program,
            'loyalty_points': random.randint(0, 1000) if loyalty_program else 0,
            'signup_date_key': to_date_key(signup_date),
            'last_interaction_date_key': to_date_key(fake.date_between(start_date=last_purchase_date, end_date=DATA_END_DATE)),
            'income_level': None if random.random() < 0.10 else random.choices(INCOME_LEVELS, weights=INCOME_WEIGHTS, k=1)[0]
        }
        writer.writerow(customer_row)

        if random.random() < 0.03:
            potential_duplicates_data.append(customer_row.copy())

    # Ajout des doublons à la fin du fichier.
    for dup_record in potential_duplicates_data:
        dup_record['customer_business_key'] = dup_record['customer_business_key'] + 1000000  # Nouvelle clé primaire unique
        writer.writerow(dup_record)
print("dim_customer.csv généré.")


# Génération des fournisseurs
suppliers_data = []
fake_generic = Faker()

for i in range(1, NUM_SUPPLIERS + 1):
    suppliers_data.append({
        'supplier_business_key': i,
        'supplier_type': random.choice(SUPPLIER_TYPES),
        'company_name': fake_generic.company(),
        'contact_name': fake_generic.name(),
        'contact_title': random.choice(CONTACT_TITLES),
        'location_business_key': NUM_STORES + i,
        'home_page': fake_generic.url(),
        'credit_rating': random.choice(CREDIT_RATINGS),
        'contract_start_date': fake_generic.date_between(start_date=BUSINESS_START_DATE, end_date=DATA_END_DATE),
        'contract_end_date': None
    })
df_suppliers = pd.DataFrame(suppliers_data)
df_suppliers = convert_date_columns_to_keys(df_suppliers, [
    'contract_start_date', 'contract_end_date'
])
df_suppliers.to_csv("dim_supplier.csv", index=False)
print("dim_supplier.csv généré.")

# --- 3. GÉNÉRATION DES EMPLOYÉS ET MAGASINS ---
JOB_TITLES_SALARIES = {
    'Sales Associate': (30000, 40000),
    'Cashier': (25000, 35000),
    'Stock Clerk': (28000, 38000),
    'Customer Service Representative': (30000, 45000)
}
STORE_TYPES = ['Convenience Store', 'Department Store', 'Specialty Store']

stores_data = []
employees_data = []
store_areas = random.sample(range(50, 250), NUM_STORES)
total_employees = NUM_STORES * NUM_EMPLOYEES_PER_STORE
employee_business_key_counter = 1

for i in range(1, NUM_STORES + 1):
    locale_code, _ = random.choice(LOCALES)
    fake = FAKER_INSTANCES[locale_code]
    opening_date = fake.date_between(start_date=BUSINESS_START_DATE, end_date=DATA_END_DATE)

    hire_date_director = fake.date_between(start_date=opening_date, end_date=DATA_END_DATE)
    store_director_key = employee_business_key_counter
    first_name, last_name = (fake.first_name(), fake.first_name())
    if random.random() < 0.1:
        first_name = f"{first_name} {last_name}"
        last_name = ""

    employees_data.append({
        'employee_business_key': store_director_key,
        'job_title': 'Director',
        'manager_key': None,
        'first_name': first_name,
        'last_name': last_name,
        'store_business_key': i,
        'hire_date': hire_date_director,
        'termination_date': None,
        'salary': round(random.uniform(80000, 120000), 2),
        'phone': fake.phone_number(),
        'email': fake.email(),
        'date_of_birth': fake.date_of_birth(minimum_age=35, maximum_age=65),
        'gender': random.choice(['M', 'F'])
    })
    employee_business_key_counter += 1

    hire_date_manager = fake.date_between(start_date=hire_date_director, end_date=DATA_END_DATE)
    store_manager_key = employee_business_key_counter

    employees_data.append({
        'employee_business_key': store_manager_key,
        'job_title': 'Store Manager',
        'manager_key': store_director_key,
        'first_name': fake.first_name(),
        'last_name': fake.last_name(),
        'store_business_key': i,
        'hire_date': hire_date_manager,
        'termination_date': None,
        'salary': round(random.uniform(50000, 70000), 2),
        'phone': fake.phone_number(),
        'email': fake.email(),
        'date_of_birth': fake.date_of_birth(minimum_age=28, maximum_age=60),
        'gender': random.choice(['M', 'F'])
    })
    employee_business_key_counter += 1

    for _ in range(NUM_EMPLOYEES_PER_STORE - 2):
        job_title = random.choice(list(JOB_TITLES_SALARIES.keys()))
        min_sal, max_sal = JOB_TITLES_SALARIES[job_title]
        hire_date_employee = fake.date_between(start_date=hire_date_manager, end_date=DATA_END_DATE)
        bad_date_formats = [
            hire_date_employee.strftime('%m/%d/%Y'),
            hire_date_employee.strftime('%d-%m-%Y'),
            hire_date_employee.strftime('%Y%m%d'),
            "Unknown",
            hire_date_employee.isoformat() + " 10:30:00"
        ]

        employees_data.append({
            'employee_business_key': employee_business_key_counter,
            'job_title': job_title,
            'manager_key': store_manager_key,
            'first_name': fake.first_name(),
            'last_name': fake.last_name(),
            'store_business_key': i,
            'hire_date': random.choice(bad_date_formats) if random.random() < 0.15 else hire_date_employee,
            'termination_date': fake.date_between(start_date=hire_date_employee) if random.random() < 0.05 else None,
            'salary': round(random.uniform(min_sal, max_sal), 2),
            'phone': fake.phone_number(),
            'email': fake.email(),
            'date_of_birth': fake.date_of_birth(minimum_age=18, maximum_age=55),
            'gender': random.choice(['M', 'F'])
        })
        employee_business_key_counter += 1

    closing_date = fake.date_between(start_date=opening_date) if random.random() < 0.1 else None
    location_info = GLOBAL_LOCATION_DATA[i]

    stores_data.append({
        'store_business_key': i,
        'store_name': fake.company(),
        'city' : location_info['city'],
        'country' : location_info['country'],
        'location_business_key': i,
        'store_area_m2': store_areas[i-1],
        'phone': fake.phone_number(),
        'email': fake.email(),
        'director_key': store_director_key,
        'store_type': random.choice(STORE_TYPES),
        'status': 'Closed' if closing_date else 'Open',
        'franchise_flag': random.choice([True, False]),
        'warehouse_flag': random.choice([True, False]),
        'loyalty_points_program': random.choice([True, False]),
        'opening_date': opening_date,
        'closing_date': closing_date
    })

df_stores = pd.DataFrame(stores_data)
df_stores = convert_date_columns_to_keys(df_stores, ['opening_date', 'closing_date'])
df_stores.to_csv("dim_store.csv", index=False)
print("dim_store.csv généré.")

df_employees = pd.DataFrame(employees_data)
df_employees = convert_date_columns_to_keys(df_employees, ['hire_date', 'termination_date', 'date_of_birth'])
df_employees.to_csv("dim_employee.csv", index=False)
print("dim_employee.csv généré.")

# --- 4. GÉNÉRATION DES CATÉGORIES ET PRODUITS ---

CATEGORY_HIERARCHY = {
    "Grocery": ["Beverages", "Bakery & Bread", "Dairy, Cheese & Eggs", "Meat & Seafood", "Snacks & Candy"],
    "Electronics": ["Computers & Laptops", "Smartphones & Accessories", "TV & Home Theater", "Cameras & Drones"],
    "Home & Garden": ["Kitchen & Dining", "Furniture", "Home Decor", "Gardening & Outdoor"],
    "Clothing & Apparel": ["Women's Clothing", "Men's Clothing", "Shoes & Footwear", "Accessories"],
    "Health & Beauty": ["Personal Care", "Makeup & Cosmetics", "Vitamins & Supplements"],
    "Toys & Games": ["Board Games & Puzzles", "Lego & Building Sets", "Dolls & Accessories"],
    "Sports & Outdoors": ["Exercise & Fitness", "Outdoor Recreation", "Team Sports"],
    "Books & Media": ["Fiction Books", "Non-Fiction Books", "Movies & TV Shows", "Music & Vinyls"]
}

BRANDS = ["Innovate", "Quantum", "Apex", "Stellar", "Orion", "Eclipse", "Fusion", "Pinnacle"]

PRODUCT_TEMPLATES = {
    "Beverages": ["Organic {brand} Juice", "Sparkling {brand} Water"], "Bakery & Bread": ["Artisanal {brand} Sourdough"],
    "Computers & Laptops": ["{brand} Pro Laptop 15\"", "{brand} Gaming PC Tower"],
    "Smartphones & Accessories": ["{brand} Vision Pro Smartphone", "{brand} Wireless Earbuds"],
    "Kitchen & Dining": ["{brand} Stainless Steel Pan Set", "{brand} Chef's Knife"],
    "Women's Clothing": ["{brand} Silk Blouse", "{brand} Summer Dress"], "Men's Clothing": ["{brand} Cotton T-Shirt"]
}

PACKAGE_SIZES = ["500g", "1L", "Pack of 6", "250ml", "1kg", "Single Unit"]
categories_data = []
category_business_key_counter = 1

for parent_name, subcategories in CATEGORY_HIERARCHY.items():
    parent_key = category_business_key_counter
    categories_data.append({'category_business_key': parent_key,
                            'parent_category_business_key': None,
                            'category_name': parent_name,
                            'description': f'General category for products related to {parent_name}.'}
                           )

    category_business_key_counter += 1
    for sub_name in subcategories:
        categories_data.append({'category_business_key': category_business_key_counter,
                                'parent_category_business_key': parent_key,
                                'category_name': sub_name,
                                'description': f'A subcategory of {parent_name} for items such as {sub_name}.'}
                               )

        category_business_key_counter += 1

df_categories = pd.DataFrame(categories_data)
df_categories['parent_category_business_key'] = df_categories['parent_category_business_key'].astype('Int64')
df_categories.to_csv("dim_category.csv", index=False)
print("dim_category.csv généré.")

products_data = []
sub_categories = df_categories.dropna(subset=['parent_category_business_key'])
supplier_business_keys = list(range(1, NUM_SUPPLIERS + 1))

category_name_lookup = df_categories.set_index('category_business_key')['category_name'].to_dict()

for i in range(1, NUM_PRODUCTS + 1):
    chosen_category = sub_categories.sample(n=1).iloc[0]
    templates = PRODUCT_TEMPLATES.get(chosen_category['category_name'], ["Generic {brand} Product"])
    brand = random.choice(BRANDS)
    bad_price = round(random.uniform(-50.0, 0.0), 2)
    product_name = random.choice(templates).format(brand=brand)

    subcategory_bk = chosen_category['category_business_key']
    subcategory_name = chosen_category['category_name']  # ex: "Beverages"
    parent_bk = chosen_category['parent_category_business_key']
    parent_name = category_name_lookup[parent_bk]  # ex: "Grocery

    if random.random() < 0.05:
        product_name = f"{product_name}\n(Offre spéciale)"

    products_data.append({
        'product_business_key': i,
        'product_name': product_name,
        'category': parent_name,
        'subcategory': subcategory_name,
        'category_business_key': chosen_category['category_business_key'],
        'brand_name': brand,
        'package_size': random.choice(PACKAGE_SIZES),
        'weight': round(random.uniform(0.1, 5.0), 2),
        'supplier_business_key': random.choice(supplier_business_keys),
        'quantity_per_unit': random.choice([1, 6, 12, 24]),
        'unit_price': bad_price if random.random() < 0.05 else round(random.uniform(1.50, 199.99), 2),
        'units_in_stock': random.randint(0, 500),
        'units_on_order': random.randint(0, 100),
        'reorder_level': random.randint(10, 50),
        'discontinued': random.random() < 0.05,
        'restricted': random.random() < 0.02,
        'launch_date_key': fake_generic.date_between(start_date=BUSINESS_START_DATE, end_date=DATA_END_DATE)
    })

df_products = pd.DataFrame(products_data)
df_products.to_csv("dim_product.csv", index=False)
print("dim_product.csv généré.")

# --- 5. GÉNÉRATION DES TRANSACTIONS ET VENTES ---
PAYMENT_METHODS = ['Credit Card', 'Debit Card', 'Cash', 'Online Payment']
TRANSACTION_CHANNELS = ['In-Store', 'Online']
RETURN_REASONS = ['Defective Item', 'Wrong Size', 'Not as Described']

print("Pré-chargement des clés pour la génération des faits...")
df_employees_small = df_employees[['employee_business_key', 'store_business_key']]
df_customers_small = pd.read_csv("dim_customer.csv", usecols=['customer_business_key', 'location_business_key'])
df_products_small = df_products[['product_business_key', 'unit_price']]

employee_to_store_map = df_employees_small.set_index('employee_business_key')['store_business_key'].to_dict()
customer_to_location_map = df_customers_small.set_index('customer_business_key')['location_business_key'].to_dict()
customer_business_keys = list(df_customers_small['customer_business_key'])
employee_business_keys = list(df_employees_small['employee_business_key'])
products_with_prices = df_products_small.to_dict('records')
safe_start_date = BUSINESS_START_DATE + timedelta(days=90)


print("Génération de dim_transaction.csv et fact_sales.csv...")
transactions_headers = [
    'transaction_id', 'customer_key', 'employee_key', 'payment_method', 'transaction_channel', 'invoice_number',
    'transaction_date_key', 'required_date_key', 'shipped_date_key', 'freight',
    'shipping_location_key', 'return_flag', 'return_reason'
]
sales_headers = [
    'sales_key', 'date_key', 'customer_key', 'store_key', 'product_key', 'transaction_id', 'quantity', 'unit_price', 'total_amount'
]
sales_key_counter = 1

with open('dim_transaction.csv', 'w', newline='', encoding='utf-8') as f_tx, \
     open('fact_sales.csv', 'w', newline='', encoding='utf-8') as f_sales:

    tx_writer = csv.DictWriter(f_tx, fieldnames=transactions_headers)
    sales_writer = csv.DictWriter(f_sales, fieldnames=sales_headers)
    tx_writer.writeheader()
    sales_writer.writeheader()

    for i in range(1, NUM_TRANSACTIONS + 1):
        if random.random() < 0.02:
            customer_business_key = random.randint(900_000, 999_999)
        else:
            customer_business_key = random.choice(customer_business_keys)

        employee_business_key = random.choice(employee_business_keys)
        store_business_key = employee_to_store_map.get(employee_business_key) # .get() pour éviter une erreur si la clé n'existe pas
        shipping_location_key = customer_to_location_map.get(customer_business_key)

        # Si les clés n'existent pas (à cause de données orphelines), on saute la transaction
        if store_business_key is None or shipping_location_key is None:
            continue

        transaction_date = fake_generic.date_between(start_date=safe_start_date, end_date=DATA_END_DATE)
        is_return = random.random() < 0.03

        tx_writer.writerow({
            'transaction_id': i,
            'customer_key': customer_business_key,
            'employee_key': employee_business_key,
            'payment_method': random.choice(PAYMENT_METHODS),
            'transaction_channel': random.choice(TRANSACTION_CHANNELS),
            'invoice_number': random.randint(100000, 999999),
            'transaction_date_key': to_date_key(transaction_date),
            'required_date_key': to_date_key(transaction_date + timedelta(days=random.randint(5, 15))),
            'shipped_date_key': to_date_key(transaction_date + timedelta(days=random.randint(1, 4)) if random.random() < 0.98 else None),
            'freight': round(random.uniform(5.0, 50.0), 2),
            'shipping_location_key': shipping_location_key,
            'return_flag': is_return,
            'return_reason': random.choice(RETURN_REASONS) if is_return else None
        })

        for _ in range(random.randint(1, 8)):
            product_info = random.choice(products_with_prices)
            quantity = random.randint(1, 5)
            unit_price = product_info['unit_price']

            sales_writer.writerow({
                'sales_key': sales_key_counter,
                'date_key': to_date_key(transaction_date),
                'customer_key': customer_business_key,
                'store_key': store_business_key,
                'product_key': product_info['product_business_key'],
                'transaction_id': i,
                'quantity': quantity,
                'unit_price': unit_price,
                'total_amount': round(quantity * unit_price, 2)
            })
            sales_key_counter += 1

        if i % 1000 == 0:
            print(f"  ... {i}/{NUM_TRANSACTIONS} transactions générées.", end='\r')

print(f"\n dim_transaction.csv généré.")
print(f"fact_sales.csv généré.")

print("\nTous les fichiers ont été générés avec succès.")