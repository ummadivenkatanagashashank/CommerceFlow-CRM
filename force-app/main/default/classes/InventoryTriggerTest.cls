@isTest
private class InventoryTriggerTest {

    // Create common test data
    @testSetup
    static void setupData() {

        Product__c product = new Product__c(
            Name = 'Test Laptop',
            Product_Code__c = 'INV-TEST-P001',
            SKU__c = 'INV-TEST-SKU001',
            Category__c = 'Laptop',
            Unit_Price__c = 55000,
            Active__c = true,
            Recorder_Level__c = 5
        );

        insert product;

        List<Warehouse__c> warehouses =
            new List<Warehouse__c>{

                new Warehouse__c(
                    Name = 'Test Warehouse A',
                    Warehouse_Code__c = 'INV-TEST-W001',
                    Capacity__c = 1000,
                    Active__c = true
                ),

                new Warehouse__c(
                    Name = 'Test Warehouse B',
                    Warehouse_Code__c = 'INV-TEST-W002',
                    Capacity__c = 1000,
                    Active__c = true
                )
            };

        insert warehouses;
    }

    // Helper method to create Inventory
    private static Inventory__c createInventory(
        Decimal reservedQuantity
    ) {

        Product__c product = [
            SELECT Id
            FROM Product__c
            WHERE Product_Code__c = 'INV-TEST-P001'
            LIMIT 1
        ];

        Warehouse__c warehouse = [
            SELECT Id
            FROM Warehouse__c
            WHERE Warehouse_Code__c = 'INV-TEST-W001'
            LIMIT 1
        ];

        Inventory__c inv = new Inventory__c(
            Product__c = product.Id,
            Warehouse__c = warehouse.Id,
            Quantity_On_Hand__c = 50,
            Reserved_Quantity__c = reservedQuantity,
            Last_Restocked_Date__c = Date.today()
        );

        insert inv;

        return inv;
    }

    // =====================================
    // TEST 1: Unique Key Generation
    // =====================================

    @isTest
    static void testUniqueKeyGeneration() {

        Test.startTest();

        Inventory__c inv = createInventory(0);

        Test.stopTest();

        Inventory__c savedInv = [
            SELECT Product__c,
                   Warehouse__c,
                   Inventory_Unique_Key__c
            FROM Inventory__c
            WHERE Id = :inv.Id
        ];

        String expectedKey =
            String.valueOf(savedInv.Product__c) + '-' +
            String.valueOf(savedInv.Warehouse__c);

        System.assertEquals(
            expectedKey,
            savedInv.Inventory_Unique_Key__c,
            'Unique Key must be generated correctly.'
        );
    }

    // =====================================
    // TEST 2: Duplicate Inventory Prevention
    // =====================================

    @isTest
    static void testDuplicateInventoryBlocked() {

        Inventory__c firstInv = createInventory(0);

        Inventory__c duplicateInv = new Inventory__c(
            Product__c = firstInv.Product__c,
            Warehouse__c = firstInv.Warehouse__c,
            Quantity_On_Hand__c = 20,
            Reserved_Quantity__c = 0
        );

        Test.startTest();

        Database.SaveResult result =
            Database.insert(duplicateInv, false);

        Test.stopTest();

        System.assertEquals(
            false,
            result.isSuccess(),
            'Duplicate Inventory must be blocked.'
        );

        Boolean duplicateError = false;

        for (Database.Error err : result.getErrors()) {

            if (err.getStatusCode() ==
                StatusCode.DUPLICATE_VALUE) {

                duplicateError = true;
            }
        }

        System.assertEquals(
            true,
            duplicateError,
            'Expected duplicate value error.'
        );
    }

    // =====================================
    // TEST 3: Update Warehouse and Unique Key
    // =====================================

    @isTest
    static void testWarehouseUpdate() {

        // Reserved Quantity must be zero
        Inventory__c inv = createInventory(0);

        Warehouse__c secondWarehouse = [
            SELECT Id
            FROM Warehouse__c
            WHERE Warehouse_Code__c = 'INV-TEST-W002'
            LIMIT 1
        ];

        Test.startTest();

        update new Inventory__c(
            Id = inv.Id,
            Warehouse__c = secondWarehouse.Id
        );

        Test.stopTest();

        Inventory__c savedInv = [
            SELECT Product__c,
                   Warehouse__c,
                   Inventory_Unique_Key__c
            FROM Inventory__c
            WHERE Id = :inv.Id
        ];

        String expectedKey =
            String.valueOf(savedInv.Product__c) + '-' +
            String.valueOf(secondWarehouse.Id);

        System.assertEquals(
            secondWarehouse.Id,
            savedInv.Warehouse__c
        );

        System.assertEquals(
            expectedKey,
            savedInv.Inventory_Unique_Key__c,
            'Unique Key must change with Warehouse.'
        );
    }

    // =====================================
    // TEST 4: Bulk Insert 200 Inventory Records
    // =====================================

    @isTest
    static void testBulkInventoryInsert() {

        Warehouse__c warehouse = [
            SELECT Id
            FROM Warehouse__c
            WHERE Warehouse_Code__c = 'INV-TEST-W001'
            LIMIT 1
        ];

        List<Product__c> products =
            new List<Product__c>();

        for (Integer i = 0; i < 200; i++) {

            products.add(new Product__c(
                Name = 'Bulk Product ' + i,
                Product_Code__c = 'BULK-P-' + i,
                SKU__c = 'BULK-SKU-' + i,
                Category__c = 'Laptop',
                Unit_Price__c = 1000,
                Active__c = true,
                Recorder_Level__c = 5
            ));
        }

        insert products;

        List<Inventory__c> inventories =
            new List<Inventory__c>();

        for (Product__c product : products) {

            inventories.add(new Inventory__c(
                Product__c = product.Id,
                Warehouse__c = warehouse.Id,
                Quantity_On_Hand__c = 10,
                Reserved_Quantity__c = 0
            ));
        }

        Test.startTest();

        insert inventories;

        Test.stopTest();

        Set<Id> inventoryIds =
            new Map<Id, Inventory__c>(
                inventories
            ).keySet();

        List<Inventory__c> savedInventories = [
            SELECT Product__c,
                   Warehouse__c,
                   Inventory_Unique_Key__c
            FROM Inventory__c
            WHERE Id IN :inventoryIds
        ];

        System.assertEquals(
            200,
            savedInventories.size(),
            'All 200 Inventory records must be inserted.'
        );

        Set<String> uniqueKeys = new Set<String>();

        for (Inventory__c inv : savedInventories) {

            String expectedKey =
                String.valueOf(inv.Product__c) + '-' +
                String.valueOf(inv.Warehouse__c);

            System.assertEquals(
                expectedKey,
                inv.Inventory_Unique_Key__c
            );

            uniqueKeys.add(inv.Inventory_Unique_Key__c);
        }

        System.assertEquals(
            200,
            uniqueKeys.size(),
            'All Inventory Keys must be unique.'
        );
    }

    // =====================================
    // TEST 5: Reserved Inventory Deletion Blocked
    // =====================================

    @isTest
    static void testReservedInventoryDeletionBlocked() {

        Inventory__c inv = createInventory(10);

        Test.startTest();

        Database.DeleteResult result =
            Database.delete(inv, false);

        Test.stopTest();

        System.assertEquals(
            false,
            result.isSuccess(),
            'Reserved Inventory deletion must be blocked.'
        );

        Boolean expectedError = false;

        for (Database.Error err : result.getErrors()) {

            if (err.getMessage().contains(
                'Inventory cannot be deleted while reserved stock exists'
            )) {

                expectedError = true;
            }
        }

        System.assertEquals(
            true,
            expectedError,
            'Expected Inventory deletion protection error.'
        );

        Integer remaining = [
            SELECT COUNT()
            FROM Inventory__c
            WHERE Id = :inv.Id
        ];

        System.assertEquals(1, remaining);
    }

    // =====================================
    // TEST 6: Unreserved Inventory Deletion Allowed
    // =====================================

    @isTest
    static void testUnreservedInventoryDeletionAllowed() {

        Inventory__c inv = createInventory(0);

        Test.startTest();

        delete inv;

        Test.stopTest();

        Integer remaining = [
            SELECT COUNT()
            FROM Inventory__c
            WHERE Id = :inv.Id
        ];

        System.assertEquals(
            0,
            remaining,
            'Unreserved Inventory should be deleted.'
        );
    }
}