import csv
import itertools
import random
import time
from contextlib import ExitStack
from datetime import datetime, timedelta

from faker import Faker

random.seed(42)
Faker.seed(42)
fake = Faker()
T0 = time.time()

NUM_BRANCHES = 1000
NUM_EMPLOYEES_T1 = 50000
NUM_ROOMS_T1 = 140000
NUM_GUESTS = 200000
NUM_STAYS_T1 = 800000
NUM_STAYS_T2 = 200000
ROOMS_PER_FLOOR = 30
CUTOFF_DATE = datetime(2024, 12, 31)
CUTOFF_D = CUTOFF_DATE.date()

MEAL_OFFERS = ['None', 'Breakfast Only', 'Supper Only', 'Breakfast and Supper']
ROOM_TYPES = ['Standard', 'Deluxe', 'Superior']
REQUEST_CATEGORIES = [
    'extra pillows', 'amenities restock', 'additional toilet paper',
    'ordering room service', 'towel exchange', 'wake-up call',
    'transportation request', 'equipment issue',
    'ordering a meal to a specific room', 'loud neighbor complaint',
    'bad service complaint', 'other complaint',
]
ROLES_EXCEPT_MANAGER = ['Receptionist', 'Housekeeper', 'Technician', 'Kitchen staff']
EDUCATION = ['Middle school', 'Graduate', 'First degree', 'Second degree']
RATING_CHOICES = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
RATING_CUM = list(itertools.accumulate([1, 2, 3, 5, 8, 15, 30, 20, 12, 4]))
NREQ_POP = list(range(9))
NREQ_CUM = list(itertools.accumulate([0.35, 0.25, 0.15, 0.10, 0.07, 0.04, 0.02, 0.01, 0.01]))
GUEST_POP = [1, 2, 3, 4, 5, 6]
GUEST_CUM = list(itertools.accumulate([0.55, 0.25, 0.1, 0.05, 0.03, 0.02]))

randint, choice, choices = random.randint, random.choice, random.choices

# Precomputed "N days before cutoff" date strings (used for hire dates)
DAYS_BEFORE = [(CUTOFF_D - timedelta(days=d)).isoformat() for d in range(1900)]


def dob_str(min_age, max_age):
    return (CUTOFF_D - timedelta(days=randint(min_age * 365, max_age * 365 + 364))).isoformat()


def write_rows(path, rows, delimiter, header=None):
    with open(path, 'w', newline='', encoding='utf-8') as f:
        w = csv.writer(f, delimiter=delimiter, lineterminator='\n')
        if header:
            w.writerow(header)
        w.writerows(rows)


# 1. BRANCHES
branches = []
for i in range(1, NUM_BRANCHES + 1):
    city = fake.city()
    branches.append((i, f'Marble {city}', city, fake.street_address(),
                     fake.postcode(), randint(1990, 2023)))

# 2. EMPLOYEES
HIRE_COL = 'Date of acceptance for work on the current position'
EMP_HEADER = ['EmployeeID', 'FK_BranchID', 'FirstName', 'LastName', 'Role',
              'Education', HIRE_COL, 'Date of birth', 'Boss']
employees_rows = []
emp_meta = {}


def add_employee(b_id, role, education, hire_date, dob, boss, is_lead=False):
    eid = f'EMP{len(emp_meta) + 1:04d}'
    first, last = fake.first_name(), fake.last_name()
    employees_rows.append((eid, b_id, first, last, role, education, hire_date, dob, boss))
    emp_meta[eid] = {
        'branch': b_id, 'role': role, 'lead': is_lead,
        'manager': role == 'Head Manager', 'active': True,
        'first': first, 'last': last, 'edu': education, 'dob': dob,
    }
    return eid


# Hire dates are expressed as "days before cutoff" (bigger = earlier), so a boss
# always has a strictly bigger value than their subordinates.
branch_managers, manager_days = {}, {}
for b in range(1, NUM_BRANCHES + 1):
    d = randint(1100, 1825)
    manager_days[b] = d
    branch_managers[b] = add_employee(
        b, 'Head Manager', 'Second degree', DAYS_BEFORE[d], dob_str(30, 60), None)

branch_leads = {b: {} for b in range(1, NUM_BRANCHES + 1)}
lead_days = {b: {} for b in range(1, NUM_BRANCHES + 1)}
for b in range(1, NUM_BRANCHES + 1):
    for role in ROLES_EXCEPT_MANAGER:
        d = randint(900, min(1460, manager_days[b] - 1))  # hired after the Head Manager
        lead_days[b][role] = d
        branch_leads[b][role] = add_employee(
            b, role, 'First degree', DAYS_BEFORE[d], dob_str(25, 55),
            branch_managers[b], is_lead=True)

num_regular = NUM_EMPLOYEES_T1 - NUM_BRANCHES - len(ROLES_EXCEPT_MANAGER) * NUM_BRANCHES
all_regular_roles = []
for i, role in enumerate(ROLES_EXCEPT_MANAGER):
    all_regular_roles.extend([role] * (num_regular // 4 + (1 if i < num_regular % 4 else 0)))
random.shuffle(all_regular_roles)

for idx, role in enumerate(all_regular_roles):
    b = (idx % NUM_BRANCHES) + 1
    d = randint(730, min(1095, lead_days[b][role] - 1))  # hired after their lead
    add_employee(b, role, choice(EDUCATION), DAYS_BEFORE[d], dob_str(20, 50),
                 branch_leads[b][role])

# --- T2: terminations, promotion, new hires ---
# Department leads are not terminated, so every T2 hire's boss is still working.
terminable = [e for e, m in emp_meta.items() if not m['manager'] and not m['lead']]
n_terminate = int((NUM_EMPLOYEES_T1 - NUM_BRANCHES) * 0.05)
for eid in random.sample(terminable, k=n_terminate):
    emp_meta[eid]['active'] = False

emp_meta[branch_managers[1]]['active'] = False  # old manager of branch 1 leaves

promoted = next(e for e, m in emp_meta.items()
                if m['branch'] == 1 and m['role'] == 'Receptionist'
                and m['active'] and not m['lead'])
pm = emp_meta[promoted]
promotion_date = (CUTOFF_DATE + timedelta(days=2)).strftime('%Y-%m-%d')
employees_rows.append((promoted, 1, pm['first'], pm['last'], 'Head Manager',
                       pm['edu'], promotion_date, pm['dob'], None))
pm['role'], pm['manager'] = 'Head Manager', True

# Pools of employees who can handle requests
base_active = [e for e, m in emp_meta.items() if m['active'] and not m['manager']]

NUM_NEW_HIRES_T2 = 50
new_hire_ids = []
for _ in range(NUM_NEW_HIRES_T2):
    b = randint(1, NUM_BRANCHES)
    role = choice(ROLES_EXCEPT_MANAGER)
    hire = (CUTOFF_DATE + timedelta(days=randint(1, 30))).strftime('%Y-%m-%d')
    new_hire_ids.append(add_employee(b, role, choice(EDUCATION), hire,
                                     dob_str(21, 55), branch_leads[b][role]))

# Sanity check: no one reports to a boss hired on/after their own hire date
first_hire = {}
for r in employees_rows:
    first_hire.setdefault(r[0], r[6])
bad = [r for r in employees_rows if r[8] and first_hire[r[8]] >= r[6]]
assert not bad, f'{len(bad)} employees have a boss who was not yet hired, e.g. {bad[0]}'

pool_t1 = base_active + [promoted]          # requests up to the cutoff
pool_early = base_active                    # right after cutoff, new hires not started yet
pool_full = base_active + new_hire_ids      # everyone
NEW_HIRE_END = CUTOFF_DATE + timedelta(days=30)

# 3. GUESTS & ROOMS
first_pool = [fake.first_name() for _ in range(20000)]
last_pool = [fake.last_name() for _ in range(20000)]
slug = lambda s: ''.join(ch for ch in s if ch.isalnum()).lower()
domains = [fake.free_email_domain() for _ in range(200)]


def guest_rows():
    for i in range(1, NUM_GUESTS + 1):
        f, l = choice(first_pool), choice(last_pool)
        yield (f, l, dob_str(18, 80), f'{slug(f)}.{slug(l)}{i}@{choice(domains)}',
               f'{random.randrange(10 ** 11):011d}')


room_counts = [0] * (NUM_BRANCHES + 1)
room_rows, room_ids = [], []
for i in range(1, NUM_ROOMS_T1 + 201):
    b = randint(1, NUM_BRANCHES)
    room_counts[b] += 1
    c = room_counts[b]
    flr = ((c - 1) // ROOMS_PER_FLOOR) + 1
    rm_num = flr * 100 + ((c - 1) % ROOMS_PER_FLOOR) + 1
    rid = f'R{i:05d}'
    room_ids.append(rid)
    room_rows.append((rid, b, str(rm_num), choice(ROOM_TYPES)))

# 4. SMALL OUTPUTS
write_rows('hotel_employees.csv', employees_rows, ',', EMP_HEADER)
write_rows('hotel_branches.csv', branches, ',',
           ['BranchID', 'Branch Name', 'City', 'Address', 'Postal code', 'Year opened'])
write_rows('branch.bulk', [(b[1],) for b in branches], '|')
write_rows('employee.bulk', [(e, m['first'], m['last']) for e, m in emp_meta.items()], '|')
write_rows('guest.bulk', guest_rows(), '|')
write_rows('room.bulk', room_rows, '|')

# 5. FACT ROWS (streamed straight to disk)
T1_START = CUTOFF_DATE - timedelta(days=730)
T2_START = CUTOFF_DATE + timedelta(days=1)
TOTAL_STAYS = NUM_STAYS_T1 + NUM_STAYS_T2
CATS = REQUEST_CATEGORIES
getrandbits = random.getrandbits
sample = random.sample

with ExitStack() as stack:
    def opener(path):
        f = stack.enter_context(open(path, 'w', newline='', encoding='utf-8'))
        return csv.writer(f, delimiter='|', lineterminator='\n').writerow

    write_stay = opener('stay.bulk')
    write_req = opener('request.bulk')
    write_sur = opener('survey.bulk')

    stay_n = req_n = 0
    while stay_n < TOTAL_STAYS:
        if stay_n >= NUM_STAYS_T1:
            base_day = T2_START + timedelta(days=randint(0, 88))
        else:
            base_day = T1_START + timedelta(days=randint(0, 729))
        checkin = base_day + timedelta(seconds=randint(50400, 82799))      # 14:00-22:59
        checkout = base_day + timedelta(days=randint(1, 7),
                                        seconds=randint(25200, 43199))     # 07:00-11:59
        ci_s, co_s = checkin.isoformat(' '), checkout.isoformat(' ')
        hi = max(300, int((checkout - checkin).total_seconds()) - 300)
        room_id = choice(room_ids)
        meal = choice(MEAL_OFFERS)
        num_g = choices(GUEST_POP, cum_weights=GUEST_CUM)[0]
        guest_ids = ([randint(1, NUM_GUESTS)] if num_g == 1
                     else sample(range(1, NUM_GUESTS + 1), num_g))

        for g_id in guest_ids:
            stay_n += 1
            sid = f'STAY{stay_n:07d}'
            write_stay((sid, g_id, room_id, ci_s, co_s, meal))

            for _ in range(choices(NREQ_POP, cum_weights=NREQ_CUM)[0]):
                req_time = checkin + timedelta(seconds=randint(300, hi))
                res_time = req_time + timedelta(seconds=randint(300, 10800))
                if req_time <= CUTOFF_DATE:
                    pool = pool_t1
                elif req_time > NEW_HIRE_END:
                    pool = pool_full
                else:
                    pool = pool_early
                req_n += 1
                write_req((f'REQ{req_n:08d}', sid, choice(pool), choice(CATS),
                           req_time.isoformat(' '), res_time.isoformat(' '),
                           getrandbits(1)))

            o, s, r = choices(RATING_CHOICES, cum_weights=RATING_CUM, k=3)
            write_sur((f'SUR{stay_n:07d}', sid, o, s, r))

print(f'Done: {stay_n} stays, {req_n} requests in {time.time() - T0:.0f}s')
