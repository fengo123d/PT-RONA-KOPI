FROM php:8.3-apache
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends mariadb-server mariadb-client libonig-dev \
    && docker-php-ext-install pdo_mysql mysqli mbstring \
    && a2enmod rewrite headers \
    && rm -rf /var/lib/apt/lists/*
COPY api_accounting.php /var/www/html/api_accounting.php
COPY rona_kopi_patch/ /var/www/html/rona_kopi_patch/
COPY docker-entrypoint.sh /usr/local/bin/rona-entrypoint
COPY 000-default.conf /etc/apache2/sites-available/000-default.conf
RUN chmod +x /usr/local/bin/rona-entrypoint \
    && mkdir -p /run/mysqld /var/www/html/rona_kopi_patch/private_uploads/contact_kyc /var/www/html/rona_kopi_patch/private_uploads/crm_proofs \
    && chown -R www-data:www-data /var/www/html/rona_kopi_patch/private_uploads \
    && chown -R mysql:mysql /var/lib/mysql /run/mysqld \
    && printf 'upload_max_filesize=12M\npost_max_size=14M\nmemory_limit=256M\n' > /usr/local/etc/php/conf.d/rona.ini
WORKDIR /var/www/html/rona_kopi_patch
EXPOSE 10000
CMD ["/usr/local/bin/rona-entrypoint"]
