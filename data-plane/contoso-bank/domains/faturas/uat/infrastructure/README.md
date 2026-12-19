# Ofertas UAT para Cartões e Faturas

- [ObjectStorage](object-storage/stack.yaml): bucket privado para faturas simuladas; [Lab 20](../../../../../../labs/20-uat-object-storage.md).
- [Database](database/stack.yaml): um writer Aurora PostgreSQL em sub-redes privadas; [Lab 21](../../../../../../labs/21-uat-database.md).

Cada oferta tem uma aprovação e um state independentes. Os dois labs entram em `make all`. O [Lab 22](../../../../../../labs/22-uat-faturas.md) integra o pod aos serviços, em um passo separado.
