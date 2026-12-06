@isTest
private class OrderFulfillmentTest {

    @testSetup
    static void setupTestData() {
        OrderTriggerTest.createTestData();
    }

    // Create reserved Order
    private static Order__c createReservedOrder(
        String productCode,
        String warehouseCode,
        Decimal quantity,
        String paymentType
    ) {
        Id wh = OrderTriggerTest.getWarehouseId(
            warehouseCode
        );

        Product__c product = OrderTriggerTest.getProduct(
            productCode
        );

        Order__c ord = OrderTriggerTest.buildOrder(
            OrderTriggerTest.getCustomerId(), wh
        );

        ord.Payment_Type__c = paymentType;

        insert ord;

        OrderTriggerTest.addItem(
            ord.Id, product, quantity
        );

        OrderTriggerTest.confirmOrder(ord.Id);

        return OrderTriggerTest.getOrder(ord.Id);
    }

    // Build Shipment
    private static Shipment__c buildShipment(
        Order__c ord, String trackingNumber
    ) {
        return new Shipment__c(
            Order__c = ord.Id,
            Warehouse__c = ord.Fulfillment_Warehouse__c,
            Shipment_Status__c = 'Pending',
            Shipping_Carrier__c = 'Blue Dart',
            Tracking_Number__c = trackingNumber,
            Delivery_Address__c = 'Test Delivery Address'
        );
    }

    // Create Packed Shipment
    private static Shipment__c createPackedShipment(
        Order__c ord, String trackingNumber
    ) {
        Shipment__c shp = buildShipment(
            ord, trackingNumber
        );

        insert shp;

        changeShipmentStatus(shp.Id, 'Packed');

        return getShipment(shp.Id);
    }

    // Change Shipment Status
    private static void changeShipmentStatus(
        Id shipmentId, String status
    ) {
        update new Shipment__c(
            Id = shipmentId,
            Shipment_Status__c = status
        );
    }

    // Retrieve Shipment
    private static Shipment__c getShipment(Id shipmentId) {
        return [
            SELECT Id, Order__c, Warehouse__c,
                   Shipment_Status__c, Tracking_Number__c,
                   Shipping_Date__c,
                   Expected_Delivery_Date__c,
                   Actual_Delivery_Date__c,
                   Shipping_Carrier__c
            FROM Shipment__c
            WHERE Id = :shipmentId
        ];
    }

    // Create Successful Payment
    private static void createPayment(
        Id orderId, String transactionId
    ) {
        Order__c ord = OrderTriggerTest.getOrder(orderId);

        insert new Payment__c(
            Order__c = orderId,
            Payment_Amount__c = ord.Order_Total__c,
            Payment_Method__c = 'UPI',
            Payment_Status__c = 'Successful',
            Transaction_ID__c = transactionId,
            Payment_Date__c = System.now()
        );
    }

    // TEST 1: Complete COD Shipment Lifecycle
    @isTest
    static void testCODShipmentLifecycle() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Id wh = ord.Fulfillment_Warehouse__c;

        Id productId =
            OrderTriggerTest.getProduct('OT-P001').Id;

        Shipment__c shp = buildShipment(
            ord, 'TEST-COD-001'
        );

        insert shp;

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Confirmed', 'Reserved'
        );

        OrderTriggerTest.assertInventory(
            productId, wh, 100, 15, 85
        );

        changeShipmentStatus(shp.Id, 'Packed');

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Processing', 'Reserved'
        );

        OrderTriggerTest.assertInventory(
            productId, wh, 100, 15, 85
        );

        Test.startTest();

        changeShipmentStatus(shp.Id, 'Shipped');

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Shipped', 'Deducted'
        );

        OrderTriggerTest.assertInventory(
            productId, wh, 95, 10, 85
        );

        Shipment__c shipped = getShipment(shp.Id);

        System.assertEquals(
            Date.today(), shipped.Shipping_Date__c
        );

        System.assertEquals(
            Date.today().addDays(3),
            shipped.Expected_Delivery_Date__c
        );

        changeShipmentStatus(shp.Id, 'In Transit');

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Shipped', 'Deducted'
        );

        OrderTriggerTest.assertInventory(
            productId, wh, 95, 10, 85
        );

        changeShipmentStatus(shp.Id, 'Delivered');

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Delivered', 'Deducted'
        );

        OrderTriggerTest.assertInventory(
            productId, wh, 95, 10, 85
        );

        System.assertEquals(
            Date.today(),
            getShipment(shp.Id).Actual_Delivery_Date__c
        );
    }

    // TEST 2: Prepaid Payment Eligibility
    @isTest
    static void testPrepaidPaymentEligibility() {

        Order__c ord = createReservedOrder(
            'OT-P002', 'OT-W002', 2, 'Prepaid'
        );

        Id wh = ord.Fulfillment_Warehouse__c;

        Id productId =
            OrderTriggerTest.getProduct('OT-P002').Id;

        Shipment__c shp = createPackedShipment(
            ord, 'TEST-PREPAID-001'
        );

        Test.startTest();

        Database.SaveResult result = Database.update(
            new Shipment__c(
                Id = shp.Id,
                Shipment_Status__c = 'Shipped'
            ), false
        );

        System.assertEquals(false, result.isSuccess());

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Processing', 'Reserved'
        );

        OrderTriggerTest.assertInventory(
            productId, wh, 100, 2, 98
        );

        Shipment__c failed = getShipment(shp.Id);

        System.assertEquals(
            'Packed', failed.Shipment_Status__c
        );

        System.assertEquals(
            null, failed.Shipping_Date__c
        );

        System.assertEquals(
            null, failed.Expected_Delivery_Date__c
        );

        createPayment(ord.Id, 'TEST-TXN-001');

        Order__c paidOrder =
            OrderTriggerTest.getOrder(ord.Id);

        System.assertEquals(
            paidOrder.Order_Total__c,
            paidOrder.Total_Paid__c
        );

        System.assertEquals(
            'Paid', paidOrder.Payment_Status__c
        );

        System.assertEquals(
            0, paidOrder.Payment_Balance__c
        );

        changeShipmentStatus(shp.Id, 'Shipped');

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Shipped', 'Deducted'
        );

        OrderTriggerTest.assertInventory(
            productId, wh, 98, 0, 98
        );
    }

    // TEST 3: Duplicate Deduction Prevention
    @isTest
    static void testDuplicateDeduction() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Shipment__c shp = createPackedShipment(
            ord, 'TEST-DUP-001'
        );

        changeShipmentStatus(shp.Id, 'Shipped');

        Test.startTest();

        update new Shipment__c(
            Id = shp.Id,
            Shipping_Carrier__c = 'Delhivery'
        );

        update new Shipment__c(
            Id = shp.Id,
            Delivery_Address__c = 'Updated Address'
        );

        Test.stopTest();

        OrderTriggerTest.assertInventory(
            OrderTriggerTest.getProduct('OT-P001').Id,
            ord.Fulfillment_Warehouse__c,
            95, 10, 85
        );

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Shipped', 'Deducted'
        );
    }

    // TEST 4: Multiple Product Deduction
    @isTest
    static void testMultipleProductDeduction() {

        Id wh = OrderTriggerTest.getWarehouseId('OT-W002');

        Product__c laptop =
            OrderTriggerTest.getProduct('OT-P001');

        Product__c mobile =
            OrderTriggerTest.getProduct('OT-P002');

        Order__c ord =
            OrderTriggerTest.createDraftOrder(wh);

        insert new List<Order_Item__c>{
            OrderTriggerTest.buildItem(ord.Id, laptop, 2),
            OrderTriggerTest.buildItem(ord.Id, laptop, 3),
            OrderTriggerTest.buildItem(ord.Id, mobile, 4)
        };

        OrderTriggerTest.confirmOrder(ord.Id);

        Shipment__c shp = createPackedShipment(
            OrderTriggerTest.getOrder(ord.Id),
            'TEST-MULTI-001'
        );

        Test.startTest();

        changeShipmentStatus(shp.Id, 'Shipped');

        Test.stopTest();

        OrderTriggerTest.assertInventory(
            laptop.Id, wh, 45, 0, 45
        );

        OrderTriggerTest.assertInventory(
            mobile.Id, wh, 96, 0, 96
        );

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Shipped', 'Deducted'
        );
    }

    // TEST 5: Confirmed Order Stock Release
    @isTest
    static void testConfirmedStockRelease() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 10,
            'Cash on Delivery'
        );

        Id productId =
            OrderTriggerTest.getProduct('OT-P001').Id;

        OrderTriggerTest.assertInventory(
            productId,
            ord.Fulfillment_Warehouse__c,
            100, 20, 80
        );

        Test.startTest();

        OrderTriggerTest.changeStatus(
            ord.Id, 'Cancelled'
        );

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Cancelled', 'Released'
        );

        OrderTriggerTest.assertInventory(
            productId,
            ord.Fulfillment_Warehouse__c,
            100, 10, 90
        );
    }

    // TEST 6: Processing Order Stock Release
    @isTest
    static void testProcessingStockRelease() {

        Order__c ord = createReservedOrder(
            'OT-P002', 'OT-W002', 5,
            'Cash on Delivery'
        );

        Shipment__c shp = createPackedShipment(
            ord, 'TEST-CANCEL-001'
        );

        Test.startTest();

        OrderTriggerTest.changeStatus(
            ord.Id, 'Cancelled'
        );

        Database.SaveResult result = Database.update(
            new Shipment__c(
                Id = shp.Id,
                Shipment_Status__c = 'Shipped'
            ), false
        );

        System.assertEquals(false, result.isSuccess());

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Cancelled', 'Released'
        );

        OrderTriggerTest.assertInventory(
            OrderTriggerTest.getProduct('OT-P002').Id,
            ord.Fulfillment_Warehouse__c,
            100, 0, 100
        );

        System.assertEquals(
            'Packed', getShipment(shp.Id).Shipment_Status__c
        );
    }

    // TEST 7: Multiple Product Stock Release
    @isTest
    static void testMultipleProductRelease() {

        Id wh = OrderTriggerTest.getWarehouseId('OT-W002');

        Product__c laptop =
            OrderTriggerTest.getProduct('OT-P001');

        Product__c mobile =
            OrderTriggerTest.getProduct('OT-P002');

        Order__c ord =
            OrderTriggerTest.createDraftOrder(wh);

        insert new List<Order_Item__c>{
            OrderTriggerTest.buildItem(ord.Id, laptop, 2),
            OrderTriggerTest.buildItem(ord.Id, laptop, 3),
            OrderTriggerTest.buildItem(ord.Id, mobile, 4)
        };

        OrderTriggerTest.confirmOrder(ord.Id);

        Test.startTest();

        OrderTriggerTest.changeStatus(
            ord.Id, 'Cancelled'
        );

        Test.stopTest();

        OrderTriggerTest.assertInventory(
            laptop.Id, wh, 50, 0, 50
        );

        OrderTriggerTest.assertInventory(
            mobile.Id, wh, 100, 0, 100
        );

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Cancelled', 'Released'
        );
    }

    // TEST 8: CORRECTED Duplicate Release
    @isTest
    static void testDuplicateRelease() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        OrderTriggerTest.changeStatus(
            ord.Id, 'Cancelled'
        );

        Test.startTest();

        update new Order__c(
            Id = ord.Id,
            Shipping_Address__c = 'Updated Address'
        );

        Database.SaveResult result = Database.update(
            new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Confirmed'
            ), false
        );

        System.assertEquals(
            false,
            result.isSuccess(),
            'Cancelled Order must not be reopened.'
        );

        Test.stopTest();

        OrderTriggerTest.assertInventory(
            OrderTriggerTest.getProduct('OT-P001').Id,
            ord.Fulfillment_Warehouse__c,
            100, 10, 90
        );

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Cancelled', 'Released'
        );
    }

    // TEST 9: Shipped Order Cancellation Protection
    @isTest
    static void testShippedCancellationBlocked() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Shipment__c shp = createPackedShipment(
            ord, 'TEST-SHIP-CANCEL'
        );

        changeShipmentStatus(shp.Id, 'Shipped');

        Test.startTest();

        OrderTriggerTest.assertBlocked(
            Database.update(
                new Order__c(
                    Id = ord.Id,
                    Order_Status__c = 'Cancelled'
                ), false
            ),
            'Invalid status transition'
        );

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Shipped', 'Deducted'
        );

        OrderTriggerTest.assertInventory(
            OrderTriggerTest.getProduct('OT-P001').Id,
            ord.Fulfillment_Warehouse__c,
            95, 10, 85
        );
    }

    // TEST 10: Direct Order Shipping Protection
    @isTest
    static void testDirectShippingBlocked() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        createPackedShipment(ord, 'TEST-DIRECT-001');

        Test.startTest();

        OrderTriggerTest.assertBlocked(
            Database.update(
                new Order__c(
                    Id = ord.Id,
                    Order_Status__c = 'Shipped'
                ), false
            ),
            'A Shipped Shipment is required'
        );

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Processing', 'Reserved'
        );

        OrderTriggerTest.assertInventory(
            OrderTriggerTest.getProduct('OT-P001').Id,
            ord.Fulfillment_Warehouse__c,
            100, 15, 85
        );
    }

    // TEST 11: Payment Type Protection
    @isTest
    static void testPaymentTypeProtection() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5, 'Prepaid'
        );

        Test.startTest();

        OrderTriggerTest.assertBlocked(
            Database.update(
                new Order__c(
                    Id = ord.Id,
                    Payment_Type__c = 'Cash on Delivery'
                ), false
            ),
            'Payment Type cannot be changed'
        );

        Test.stopTest();

        System.assertEquals(
            'Prepaid',
            OrderTriggerTest.getOrder(ord.Id).Payment_Type__c
        );
    }

    // TEST 12: Shipment Warehouse Protection
    @isTest
    static void testShipmentWarehouseProtection() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Shipment__c shp = buildShipment(
            ord, 'TEST-WAREHOUSE-001'
        );

        shp.Warehouse__c =
            OrderTriggerTest.getWarehouseId('OT-W002');

        Test.startTest();

        OrderTriggerTest.assertBlocked(
            Database.insert(shp, false),
            'Shipment Warehouse must match'
        );

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Confirmed', 'Reserved'
        );
    }

    // TEST 13: Duplicate Shipment Protection
    @isTest
    static void testDuplicateShipmentBlocked() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        insert buildShipment(ord, 'TEST-FIRST-001');

        Test.startTest();

        Database.SaveResult result = Database.insert(
            buildShipment(ord, 'TEST-SECOND-001'),
            false
        );

        Test.stopTest();

        System.assertEquals(false, result.isSuccess());

        System.assertEquals(1, [
            SELECT COUNT() FROM Shipment__c
            WHERE Order__c = :ord.Id
        ]);
    }

    // TEST 14: Shipment Reparenting Protection
    @isTest
    static void testShipmentReparentingBlocked() {

        Order__c first = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Order__c second = createReservedOrder(
            'OT-P001', 'OT-W001', 2,
            'Cash on Delivery'
        );

        Shipment__c shp = buildShipment(
            first, 'TEST-REPARENT-001'
        );

        insert shp;

        Test.startTest();

        OrderTriggerTest.assertBlocked(
            Database.update(
                new Shipment__c(
                    Id = shp.Id,
                    Order__c = second.Id
                ), false
            ),
            'associated Order cannot be changed'
        );

        Test.stopTest();

        System.assertEquals(
            first.Id, getShipment(shp.Id).Order__c
        );
    }

    // TEST 15: Shipment Deletion Protection
    @isTest
    static void testShipmentDeletionBlocked() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Shipment__c shp = createPackedShipment(
            ord, 'TEST-DELETE-001'
        );

        changeShipmentStatus(shp.Id, 'Shipped');
        changeShipmentStatus(shp.Id, 'Delivered');

        Test.startTest();

        Database.DeleteResult result =
            Database.delete(shp, false);

        Test.stopTest();

        System.assertEquals(false, result.isSuccess());

        System.assert(
            OrderTriggerTest.getErrors(result.getErrors())
            .contains('Dispatched Shipments cannot be deleted')
        );

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Delivered', 'Deducted'
        );

        OrderTriggerTest.assertInventory(
            OrderTriggerTest.getProduct('OT-P001').Id,
            ord.Fulfillment_Warehouse__c,
            95, 10, 85
        );
    }

    // TEST 16: Invalid Shipment Transition
    @isTest
    static void testInvalidShipmentTransition() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Shipment__c shp = buildShipment(
            ord, 'TEST-INVALID-001'
        );

        insert shp;

        Test.startTest();

        Database.SaveResult result = Database.update(
            new Shipment__c(
                Id = shp.Id,
                Shipment_Status__c = 'Delivered'
            ), false
        );

        Test.stopTest();

        System.assertEquals(false, result.isSuccess());

        System.assertEquals(
            'Pending', getShipment(shp.Id).Shipment_Status__c
        );

        OrderTriggerTest.assertInventory(
            OrderTriggerTest.getProduct('OT-P001').Id,
            ord.Fulfillment_Warehouse__c,
            100, 15, 85
        );
    }

    // TEST 17: Bulk Cancellation - 200 Orders
    @isTest
    static void testBulkCancellation() {

        Id wh = OrderTriggerTest.getWarehouseId('OT-W001');
        Id customer = OrderTriggerTest.getCustomerId();

        Product__c product =
            OrderTriggerTest.getProduct('OT-P002');

        List<Order__c> orders = new List<Order__c>();

        for (Integer i = 0; i < 200; i++) {

            orders.add(
                OrderTriggerTest.buildOrder(customer, wh)
            );
        }

        insert orders;

        List<Order_Item__c> items =
            new List<Order_Item__c>();

        List<Order__c> confirmations =
            new List<Order__c>();

        List<Order__c> cancellations =
            new List<Order__c>();

        Set<Id> ids = new Set<Id>();

        for (Order__c ord : orders) {

            ids.add(ord.Id);

            items.add(
                OrderTriggerTest.buildItem(
                    ord.Id, product, 1
                )
            );

            confirmations.add(new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Confirmed'
            ));

            cancellations.add(new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Cancelled'
            ));
        }

        insert items;
        update confirmations;

        OrderTriggerTest.assertInventory(
            product.Id, wh, 500, 200, 300
        );

        Test.startTest();

        update cancellations;

        Test.stopTest();

        System.assertEquals(200, [
            SELECT COUNT() FROM Order__c
            WHERE Id IN :ids
            AND Order_Status__c = 'Cancelled'
            AND Inventory_Processing_Status__c = 'Released'
        ]);

        OrderTriggerTest.assertInventory(
            product.Id, wh, 500, 0, 500
        );
    }

    // TEST 18: Bulk Shipment Dispatch
    @isTest
    static void testBulkShipmentDispatch() {

        Id wh = OrderTriggerTest.getWarehouseId('OT-W001');
        Id customer = OrderTriggerTest.getCustomerId();

        Product__c product =
            OrderTriggerTest.getProduct('OT-P002');

        List<Order__c> orders = new List<Order__c>();

        for (Integer i = 0; i < 20; i++) {

            orders.add(
                OrderTriggerTest.buildOrder(customer, wh)
            );
        }

        insert orders;

        List<Order_Item__c> items =
            new List<Order_Item__c>();

        List<Order__c> confirmations =
            new List<Order__c>();

        List<Shipment__c> shipments =
            new List<Shipment__c>();

        Set<Id> ids = new Set<Id>();

        Integer index = 0;

        for (Order__c ord : orders) {

            ids.add(ord.Id);

            items.add(
                OrderTriggerTest.buildItem(
                    ord.Id, product, 1
                )
            );

            confirmations.add(new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Confirmed'
            ));

            shipments.add(
                buildShipment(
                    ord, 'TEST-BULK-' + index
                )
            );

            index++;
        }

        insert items;
        update confirmations;
        insert shipments;

        List<Shipment__c> packed =
            new List<Shipment__c>();

        List<Shipment__c> shipped =
            new List<Shipment__c>();

        for (Shipment__c shp : shipments) {

            packed.add(new Shipment__c(
                Id = shp.Id,
                Shipment_Status__c = 'Packed'
            ));

            shipped.add(new Shipment__c(
                Id = shp.Id,
                Shipment_Status__c = 'Shipped'
            ));
        }

        update packed;

        OrderTriggerTest.assertInventory(
            product.Id, wh, 500, 20, 480
        );

        Test.startTest();

        update shipped;

        Test.stopTest();

        System.assertEquals(20, [
            SELECT COUNT() FROM Order__c
            WHERE Id IN :ids
            AND Order_Status__c = 'Shipped'
            AND Inventory_Processing_Status__c = 'Deducted'
        ]);

        OrderTriggerTest.assertInventory(
            product.Id, wh, 480, 0, 480
        );
    }

    // TEST 19: Cancellation Rollback
    @isTest
    static void testCancellationRollback() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Id productId =
            OrderTriggerTest.getProduct('OT-P001').Id;

        Test.startTest();

        Savepoint sp = Database.setSavepoint();

        OrderTriggerTest.changeStatus(
            ord.Id, 'Cancelled'
        );

        OrderTriggerTest.assertInventory(
            productId,
            ord.Fulfillment_Warehouse__c,
            100, 10, 90
        );

        Database.rollback(sp);

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Confirmed', 'Reserved'
        );

        OrderTriggerTest.assertInventory(
            productId,
            ord.Fulfillment_Warehouse__c,
            100, 15, 85
        );
    }

    // TEST 20: Shipment Deduction Rollback
    @isTest
    static void testDeductionRollback() {

        Order__c ord = createReservedOrder(
            'OT-P001', 'OT-W001', 5,
            'Cash on Delivery'
        );

        Shipment__c shp = createPackedShipment(
            ord, 'TEST-ROLLBACK-001'
        );

        Id productId =
            OrderTriggerTest.getProduct('OT-P001').Id;

        Test.startTest();

        Savepoint sp = Database.setSavepoint();

        changeShipmentStatus(shp.Id, 'Shipped');

        OrderTriggerTest.assertInventory(
            productId,
            ord.Fulfillment_Warehouse__c,
            95, 10, 85
        );

        Database.rollback(sp);

        Test.stopTest();

        OrderTriggerTest.assertOrderStatus(
            ord.Id, 'Processing', 'Reserved'
        );

        OrderTriggerTest.assertInventory(
            productId,
            ord.Fulfillment_Warehouse__c,
            100, 15, 85
        );

        Shipment__c rolledBack = getShipment(shp.Id);

        System.assertEquals(
            'Packed', rolledBack.Shipment_Status__c
        );

        System.assertEquals(
            null, rolledBack.Shipping_Date__c
        );
    }
}