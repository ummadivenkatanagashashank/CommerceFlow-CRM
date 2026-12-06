@isTest
private class OrderItemTriggerTest {

    // Common test data
    @testSetup
    static void setupData() {

        Account customer = new Account(
            Name = 'Test Customer'
        );
        insert customer;

        Product__c product = new Product__c(
            Name = 'Test Laptop',
            Product_Code__c = 'OI-TEST-P001',
            SKU__c = 'OI-TEST-SKU001',
            Category__c = 'Laptop',
            Unit_Price__c = 55000,
            Active__c = true,
            Recorder_Level__c = 5
        );
        insert product;

        Warehouse__c warehouse = new Warehouse__c(
            Name = 'Test Warehouse',
            Warehouse_Code__c = 'OI-TEST-W001',
            Capacity__c = 1000,
            Active__c = true
        );
        insert warehouse;

        // NEW: Inventory for reservation testing
        Inventory__c inventory = new Inventory__c(
            Product__c = product.Id,
            Warehouse__c = warehouse.Id,
            Quantity_On_Hand__c = 500,
            Reserved_Quantity__c = 0,
            Last_Restocked_Date__c = Date.today()
        );
        insert inventory;
    }

    // Helper: Create Draft Order
    private static Order__c createDraftOrder() {

        Account customer = [
            SELECT Id FROM Account LIMIT 1
        ];

        Warehouse__c warehouse = [
            SELECT Id FROM Warehouse__c LIMIT 1
        ];

        Order__c ord = new Order__c(
            Customer__c = customer.Id,
            Customer_Contact__c = customer.Id,
            Order_Date__c = Date.today(),
            Order_Status__c = 'Draft',
            Payment_Type__c = 'Cash on Delivery',
            Shipping_Address__c = 'Hyderabad',
            Fulfillment_Warehouse__c = warehouse.Id
        );

        insert ord;

        return ord;
    }

    // Helper: Build Order Item
    private static Order_Item__c buildItem(
        Id orderId,
        Decimal quantity
    ) {

        Product__c product = [
            SELECT Id FROM Product__c LIMIT 1
        ];

        return new Order_Item__c(
            Order__c = orderId,
            Product__c = product.Id,
            Quantity__c = quantity,
            Unit_Price__c = 55000
        );
    }

    // Helper: Confirm Order
    private static void confirmOrder(Order__c ord) {

        update new Order__c(
            Id = ord.Id,
            Order_Status__c = 'Confirmed'
        );
    }

    // Helper: Retrieve error details
    private static String getErrorDetails(
        Database.Error[] errors
    ) {

        List<String> messages = new List<String>();

        for (Database.Error err : errors) {

            messages.add(
                String.valueOf(err.getStatusCode()) +
                ': ' + err.getMessage()
            );
        }

        return String.join(messages, ' | ');
    }

    // Helper: Verify Order Item protection error
    private static void assertBlocked(
        Database.Error[] errors
    ) {

        System.assert(
            !errors.isEmpty(),
            'An error must be returned.'
        );

        Boolean foundExpectedError = false;

        for (Database.Error err : errors) {

            if (err.getMessage().contains(
                'when the Order is in Draft status'
            )) {

                foundExpectedError = true;
            }
        }

        System.assert(
            foundExpectedError,
            'Expected Order Item protection error. ' +
            'Actual error: ' + getErrorDetails(errors)
        );
    }

    // ==========================================
    // TEST 1: Insert Item into Draft Order
    // ==========================================

    @isTest
    static void testDraftInsert() {

        Order__c ord = createDraftOrder();

        Order_Item__c item = buildItem(ord.Id, 2);

        Test.startTest();

        insert item;

        Test.stopTest();

        Order_Item__c result = [
            SELECT Quantity__c,
                   Unit_Price__c,
                   Line_Total__c
            FROM Order_Item__c
            WHERE Id = :item.Id
        ];

        System.assertEquals(2, result.Quantity__c);
        System.assertEquals(55000, result.Unit_Price__c);
        System.assertEquals(110000, result.Line_Total__c);
    }

    // ==========================================
    // TEST 2: Update Item in Draft Order
    // ==========================================

    @isTest
    static void testDraftUpdate() {

        Order__c ord = createDraftOrder();

        Order_Item__c item = buildItem(ord.Id, 2);
        insert item;

        Order_Item__c itemToUpdate =
            new Order_Item__c(
                Id = item.Id,
                Quantity__c = 3
            );

        Test.startTest();

        Database.SaveResult result =
            Database.update(itemToUpdate, false);

        Test.stopTest();

        System.assert(
            result.isSuccess(),
            'Draft update should succeed. Actual error: ' +
            getErrorDetails(result.getErrors())
        );

        Order_Item__c savedItem = [
            SELECT Quantity__c,
                   Line_Total__c
            FROM Order_Item__c
            WHERE Id = :item.Id
        ];

        System.assertEquals(3, savedItem.Quantity__c);
        System.assertEquals(165000, savedItem.Line_Total__c);
    }

    // ==========================================
    // TEST 3: Delete Item from Draft Order
    // ==========================================

    @isTest
    static void testDraftDelete() {

        Order__c ord = createDraftOrder();

        Order_Item__c item = buildItem(ord.Id, 1);
        insert item;

        Test.startTest();

        delete item;

        Test.stopTest();

        Integer remaining = [
            SELECT COUNT()
            FROM Order_Item__c
            WHERE Id = :item.Id
        ];

        System.assertEquals(0, remaining);
    }

    // ==========================================
    // TEST 4: Block Insert into Confirmed Order
    // ==========================================

    @isTest
    static void testConfirmedInsertBlocked() {

        Order__c ord = createDraftOrder();

        insert buildItem(ord.Id, 1);

        confirmOrder(ord);

        Order_Item__c newItem =
            buildItem(ord.Id, 2);

        Test.startTest();

        Database.SaveResult result =
            Database.insert(newItem, false);

        Test.stopTest();

        System.assertEquals(
            false,
            result.isSuccess(),
            'Confirmed Order must reject new Items.'
        );

        assertBlocked(result.getErrors());
    }

    // ==========================================
    // TEST 5: Block Update in Confirmed Order
    // ==========================================

    @isTest
    static void testConfirmedUpdateBlocked() {

        Order__c ord = createDraftOrder();

        Order_Item__c item = buildItem(ord.Id, 2);
        insert item;

        confirmOrder(ord);

        Order_Item__c itemToUpdate =
            new Order_Item__c(
                Id = item.Id,
                Quantity__c = 10
            );

        Test.startTest();

        Database.SaveResult result =
            Database.update(itemToUpdate, false);

        Test.stopTest();

        System.assertEquals(
            false,
            result.isSuccess(),
            'Confirmed Order Item update must be blocked.'
        );

        assertBlocked(result.getErrors());

        Order_Item__c savedItem = [
            SELECT Quantity__c,
                   Line_Total__c
            FROM Order_Item__c
            WHERE Id = :item.Id
        ];

        System.assertEquals(2, savedItem.Quantity__c);
        System.assertEquals(110000, savedItem.Line_Total__c);
    }

    // ==========================================
    // TEST 6: Block Delete from Confirmed Order
    // ==========================================

    @isTest
    static void testConfirmedDeleteBlocked() {

        Order__c ord = createDraftOrder();

        Order_Item__c item = buildItem(ord.Id, 1);
        insert item;

        confirmOrder(ord);

        Test.startTest();

        Database.DeleteResult result =
            Database.delete(item, false);

        Test.stopTest();

        System.assertEquals(
            false,
            result.isSuccess(),
            'Confirmed Order Item deletion must be blocked.'
        );

        assertBlocked(result.getErrors());

        Integer remaining = [
            SELECT COUNT()
            FROM Order_Item__c
            WHERE Id = :item.Id
        ];

        System.assertEquals(1, remaining);
    }

    // ==========================================
    // TEST 7: Prevent Changing Parent Order
    // ==========================================

    @isTest
    static void testReparentingBlocked() {

        Order__c firstOrder = createDraftOrder();
        Order__c secondOrder = createDraftOrder();

        Order_Item__c item =
            buildItem(firstOrder.Id, 1);

        insert item;

        Boolean blocked = false;

        Test.startTest();

        try {

            Order_Item__c itemToUpdate =
                new Order_Item__c(Id = item.Id);

            itemToUpdate.Order__c = secondOrder.Id;

            Database.SaveResult result =
                Database.update(itemToUpdate, false);

            if (!result.isSuccess()) {

                for (Database.Error err :
                     result.getErrors()) {

                    if (
                        err.getMessage().contains(
                            'Changing the parent Order'
                        ) ||
                        err.getStatusCode() ==
                            StatusCode.INVALID_FIELD_FOR_INSERT_UPDATE ||
                        err.getMessage().toLowerCase().contains(
                            'reparent'
                        )
                    ) {

                        blocked = true;
                    }
                }

                System.assert(
                    blocked,
                    getErrorDetails(result.getErrors())
                );
            }

        } catch (SObjectException e) {

            System.assert(
                e.getMessage().contains('Order__c') &&
                (
                    e.getMessage().contains('not writeable') ||
                    e.getMessage().contains('not writable')
                ),
                e.getMessage()
            );

            blocked = true;
        }

        Test.stopTest();

        System.assertEquals(
            true,
            blocked,
            'Changing the parent Order must be blocked.'
        );

        Order_Item__c savedItem = [
            SELECT Order__c
            FROM Order_Item__c
            WHERE Id = :item.Id
        ];

        System.assertEquals(
            firstOrder.Id,
            savedItem.Order__c
        );
    }

    // ==========================================
    // TEST 8: Restore Item into Draft Order
    // ==========================================

    @isTest
    static void testDraftUndelete() {

        Order__c ord = createDraftOrder();

        Order_Item__c item = buildItem(ord.Id, 1);
        insert item;

        delete item;

        Test.startTest();

        undelete item;

        Test.stopTest();

        Integer restoredCount = [
            SELECT COUNT()
            FROM Order_Item__c
            WHERE Id = :item.Id
        ];

        System.assertEquals(1, restoredCount);
    }

    // ==========================================
    // TEST 9: Block Restore into Confirmed Order
    // ==========================================

    @isTest
    static void testConfirmedUndeleteBlocked() {

        Order__c ord = createDraftOrder();

        Order_Item__c firstItem =
            buildItem(ord.Id, 1);

        Order_Item__c secondItem =
            buildItem(ord.Id, 2);

        insert new List<Order_Item__c>{
            firstItem,
            secondItem
        };

        delete secondItem;

        confirmOrder(ord);

        Test.startTest();

        Database.UndeleteResult result =
            Database.undelete(secondItem, false);

        Test.stopTest();

        System.assertEquals(
            false,
            result.isSuccess(),
            'Confirmed Order Item restoration must be blocked.'
        );

        assertBlocked(result.getErrors());

        Integer restoredCount = [
            SELECT COUNT()
            FROM Order_Item__c
            WHERE Id = :secondItem.Id
        ];

        System.assertEquals(0, restoredCount);
    }

    // ==========================================
    // TEST 10: Bulk Insert 200 Order Items
    // ==========================================

    @isTest
    static void testBulkInsert() {

        Order__c ord = createDraftOrder();

        Product__c product = [
            SELECT Id FROM Product__c LIMIT 1
        ];

        List<Order_Item__c> items =
            new List<Order_Item__c>();

        for (Integer i = 0; i < 200; i++) {

            items.add(new Order_Item__c(
                Order__c = ord.Id,
                Product__c = product.Id,
                Quantity__c = 1,
                Unit_Price__c = 55000
            ));
        }

        Test.startTest();

        insert items;

        Test.stopTest();

        Integer itemCount = [
            SELECT COUNT()
            FROM Order_Item__c
            WHERE Order__c = :ord.Id
        ];

        System.assertEquals(200, itemCount);
    }

    // ==========================================
    // TEST 11: Mixed Draft and Confirmed Orders
    // ==========================================

    @isTest
    static void testMixedBulkInsert() {

        Order__c draftOrder = createDraftOrder();

        Order__c confirmedOrder = createDraftOrder();

        insert buildItem(confirmedOrder.Id, 1);

        confirmOrder(confirmedOrder);

        List<Order_Item__c> items =
            new List<Order_Item__c>{

                buildItem(draftOrder.Id, 1),

                buildItem(confirmedOrder.Id, 1)
            };

        Test.startTest();

        Database.SaveResult[] results =
            Database.insert(items, false);

        Test.stopTest();

        System.assertEquals(
            true,
            results[0].isSuccess(),
            getErrorDetails(results[0].getErrors())
        );

        System.assertEquals(
            false,
            results[1].isSuccess()
        );

        assertBlocked(results[1].getErrors());
    }
}