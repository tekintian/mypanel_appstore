## Introduction

**MariaDB** is a popular open-source relational database management system (RDBMS), a fork of MySQL, offering robust features and performance suitable for a wide range of applications.

## Features

- **SQL Support**: Fully supports SQL (Structured Query Language), enabling users to perform various database operations, including queries, inserts, updates, and deletes.
- **High Performance**: Delivers excellent performance through optimized query execution plans, indexing, caching, and multi-threaded processing.
- **Cross-Platform**: Compatible with various operating systems, including Linux, Windows, and macOS.
- **Transaction Support**: Provides ACID (Atomicity, Consistency, Isolation, Durability) compliant transaction handling to ensure data integrity and reliability.
- **Replication and High Availability**: Offers data replication, master-slave replication, and clustering to ensure high availability and redundancy.

## Security

- **Access Control**: Role-based access control limits user permissions to safeguard database access.
- **Data Encryption**: Supports encryption for data in transit and at rest to protect sensitive information from unauthorized access.
- **Authentication**: Compatible with multiple authentication methods, including username/password and SSL certificates.

## Data Types

- **Standard Data Types**: Includes integers, floating points, date/time, and strings.
- **Geospatial Data**: GIS functionality supports the storage and processing of geospatial data.

## Storage Engines

- **InnoDB**: The default storage engine, supporting transactions and foreign keys, ideal for most applications.
- **MyISAM**: Provides full-text search and high-performance inserts for specific use cases.
- **Additional Engines**: Supports other engines like Aria and TokuDB to meet diverse requirements.

## Scalability

- **Stored Procedures and Triggers**: Allows custom business logic implementation via stored procedures and triggers.
- **Plugin Support**: Extensible through a plugin system to enhance MariaDB functionality.

## Community Support

- **Active Community**: A vibrant open-source community offers documentation, forums, and support for troubleshooting.
- **Open Source**: Freely available for use, modification, and distribution, fostering innovation and flexibility.

## Images and Versions

| Version | Image | Architectures |
| --- | --- | --- |
| 11.8.6 | mariadb:11.8.6 (official image) | amd64 / arm64 |
| 11.6.2 | mariadb:11.6.2 (official image) | amd64 / arm64 |
| 11.4.10-alpine | ghcr.io/tekintian/mariadb:11.4.10-alpine3.21 (Alpine image) | amd64 |
| 10.11.16-alpine | ghcr.io/tekintian/mariadb:10.11.16-alpine3.20 (Alpine image) | amd64 |
| 10.11.10 | mariadb:10.11.10 (official image) | amd64 / arm64 |
| 10.6.25 | mariadb:10.6.25 (official image) | amd64 / arm64 |
| 10.6.16-alpine | ghcr.io/tekintian/mariadb:10.6.16-alpine3.17 (Alpine image) | amd64 |
| 10.5.17-alpine | ghcr.io/tekintian/mariadb:10.5.17-alpine3.13 (Alpine image) | amd64 |
| 10.4.25-alpine | ghcr.io/tekintian/mariadb:10.4.25-alpine3.12 (Alpine image) | amd64 |

- Alpine images are smaller and start faster, but are available for amd64 only. Use the official image versions on ARM devices.
- With the Alpine images the server log is written to `db/data/error.log` in the data directory (official images log to container stdout). You can read it via the panel file manager.
- `conf/my.cnf` is a complete, distribution-independent configuration that works with both the official and Alpine images.
- The case sensitivity policy is fixed to `lower_case_table_names=1` (table names are stored in lowercase and compared case-insensitively). This setting only takes effect when the data directory is initialized for the first time.
- If you switch an existing data directory to one with a different case sensitivity policy, you must clear `db/data` and re-initialize, otherwise the server will fail to start.
