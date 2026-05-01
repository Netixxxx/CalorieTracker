import GRDB

enum AppMigrations {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v1_initial") { db in
            try db.create(table: "profile") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("gender", .text)
                t.column("age", .integer)
                t.column("weight", .double)
                t.column("height", .double)
                t.column("activityLevel", .double)
                t.column("targetWeight", .double)
                t.column("bmr", .double)
                t.column("tdee", .double)
                t.column("goal", .text).notNull().defaults(to: "maintain")
                t.column("timezone", .text).notNull().defaults(to: "Europe/Moscow")
                t.column("reminderMorning", .text)
                t.column("reminderBreakfast", .text)
                t.column("reminderLunch", .text)
                t.column("reminderDinner", .text)
                t.column("reminderEvening", .text)
                t.column("createdAt", .datetime)
            }

            try db.create(table: "product") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("normalizedName", .text).notNull()
                t.column("calories", .double).notNull()
                t.column("protein", .double).notNull().defaults(to: 0)
                t.column("fat", .double).notNull().defaults(to: 0)
                t.column("carbs", .double).notNull().defaults(to: 0)
                t.column("source", .text).notNull().defaults(to: "manual")
            }

            try db.create(table: "meal") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("productName", .text).notNull()
                t.column("productNormalizedName", .text).notNull()
                t.column("weightGrams", .double).notNull()
                t.column("mealType", .text).notNull()
                t.column("calories", .double).notNull()
                t.column("protein", .double).notNull().defaults(to: 0)
                t.column("fat", .double).notNull().defaults(to: 0)
                t.column("carbs", .double).notNull().defaults(to: 0)
                t.column("eatenAt", .datetime).notNull()
            }

            try db.create(table: "activity") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("activityType", .text).notNull()
                t.column("durationMinutes", .integer).notNull()
                t.column("caloriesBurned", .double).notNull()
                t.column("performedAt", .datetime).notNull()
            }

            try db.create(table: "weightLog") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("weight", .double).notNull()
                t.column("loggedAt", .datetime).notNull()
            }

            try db.create(table: "reminder") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("title", .text).notNull()
                t.column("time", .text).notNull()
                t.column("active", .boolean).notNull().defaults(to: true)
            }
        }

        migrator.registerMigration("v3_productPortions") { db in
            try db.create(table: "productPortion") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("productId", .integer).notNull()
                    .references("product", column: "id", onDelete: .cascade)
                t.column("name", .text).notNull()
                t.column("grams", .double).notNull()
            }
        }

        migrator.registerMigration("v2_product_unique") { db in
            // Remove duplicates before adding the constraint; keep highest-id row per normalizedName
            try db.execute(sql: """
                DELETE FROM product
                WHERE id NOT IN (
                    SELECT MAX(id) FROM product GROUP BY normalizedName
                )
            """)
            try db.create(
                index: "product_normalizedName_unique",
                on: "product",
                columns: ["normalizedName"],
                unique: true
            )
        }
    }
}
