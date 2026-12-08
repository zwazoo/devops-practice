# Lesson 5 — Terraform AWS Infrastructure

Terraform-конфігурація для розгортання базової інфраструктури AWS: S3-бекенд для стейтів, мережа VPC та реєстр образів ECR.

## Структура проєкту

```
.
├── main.tf          # Провайдер AWS та підключення модулів
├── backend.tf       # S3-бекенд для зберігання стейтів
├── outputs.tf       # Зведені виходи з усіх модулів
└── modules/
    ├── s3-backend/  # S3-бакет + DynamoDB для блокування стейтів
    ├── vpc/         # VPC, підмережі, IGW, NAT Gateway, Route Tables
    └── ecr/         # Elastic Container Registry
```

## Модулі

### `s3-backend`

Створює S3-бакет для зберігання Terraform state-файлів та таблицю DynamoDB для запобігання одночасних змін (state locking).

| Ресурс               | Опис                                        |
| -------------------- | ------------------------------------------- |
| `aws_s3_bucket`      | Бакет з версіюванням та AES-256 шифруванням |
| `aws_dynamodb_table` | Таблиця з hash key `LockID` для блокування  |

### `vpc`

Мережева інфраструктура з повним розподілом на публічні та приватні підмережі.

| Ресурс                 | Опис                                                        |
| ---------------------- | ----------------------------------------------------------- |
| `aws_vpc`              | VPC з CIDR `10.0.0.0/16`, DNS увімкнено                     |
| `aws_subnet` (public)  | 3 публічні підмережі в 3 зонах доступності                  |
| `aws_subnet` (private) | 3 приватні підмережі в 3 зонах доступності                  |
| `aws_internet_gateway` | Вихід у інтернет для публічних підмереж                     |
| `aws_nat_gateway`      | Вихід у інтернет для приватних підмереж (однобічний)        |
| `aws_route_table`      | Окремі таблиці маршрутів для публічних і приватних підмереж |

### `ecr`

Elastic Container Registry для зберігання Docker-образів.

| Ресурс                      | Опис                                             |
| --------------------------- | ------------------------------------------------ |
| `aws_ecr_repository`        | Репозиторій із автоматичним скануванням образів  |
| `aws_ecr_repository_policy` | Дозволяє поточному AWS-акаунту push/pull образів |

## Передумови

- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.0
- Доступ до AWS із правами на S3, DynamoDB, VPC, ECR
- Регіон розгортання: **us-east-1** (N. Virginia)

## Перший запуск

При першому розгортанні S3-бакет і DynamoDB ще не існують, тому бекенд ініціалізується локально.

1. Закоментувати вміст `backend.tf`
2. Створити бекенд-ресурси:
   ```bash
   terraform init
   terraform apply -target=module.s3_backend
   ```
3. Розкоментувати `backend.tf` і мігрувати стейт у S3:
   ```bash
   terraform init -migrate-state
   ```
4. Розгорнути решту інфраструктури:
   ```bash
   terraform apply
   ```

## Команди

```bash
terraform init    # ініціалізація
terraform plan    # перегляд змін
terraform apply   # застосування
```

## Видалення інфраструктури

NAT Gateway та Elastic IP тарифікуються погодинно — видаляйте їх одразу після перевірки.

Пряме `terraform destroy` не спрацює коректно: Terraform зберігає стейт у тому самому S3-бакеті, який намагається видалити, а AWS не видаляє непорожній бакет з версіями. Правильний порядок:

1. Видалити VPC і ECR, залишивши бекенд:
   ```bash
   terraform destroy -target=module.vpc -target=module.ecr
   ```
2. Мігрувати стейт назад у локальний файл (закоментувати `backend.tf` → `terraform init -migrate-state`).
3. Вручну очистити всі версії об'єктів у S3-бакеті.
4. Видалити решту:
   ```bash
   terraform destroy
   ```
