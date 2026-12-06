@isTest
public class OrderTriggerTest {

    @testSetup
    static void setupTestData() {
        createTestData();
    }

    public static void createTestData() {

        insert new Account(Name = 'Order Test Customer');

        Product__c laptop = new Product__c(
            Name = 'Test Laptop',
            Product_Code__c = 'OT-P001',
            SKU__c = 'OT-SKU001',
            Category__c = 'Laptop',
            Unit_Price__c = 55000,
            Recorder_Level__c = 5,
            Active__c = true
        );

        Product__c mobile = new Product__c(
            Name = 'Test Mobile',
            Product_Code__c = 'OT-P002',
            SKU__c = 'OT-SKU002',
            Category__c = 'Mobile',
            Unit_Price__c = 65000,
            Recorder_Level__c = 5,
            Active__c = true
        );

        Product__c headphones = new Product__c(
            Name = 'Test Headphones',
            Product_Code__c = 'OT-P003',
            SKU__c = 'OT-SKU003',
            Category__c = 'Accessories',
            Unit_Price__c = 4500,
            Recorder_Level__c = 5,
            Active__c = true
        );

        insert new List<Product__c>{
            laptop, mobile, headphones
        };

        Warehouse__c hyd = new Warehouse__c(
            Name = 'Test Hyderabad Warehouse',
            Warehouse_Code__c = 'OT-W001',
            City__c = 'Hyderabad',
            State__c = 'Telangana',
            Capacity__c = 1000,
            Active__c = true
        );

        Warehouse__c blr = new Warehouse__c(
            Name = 'Test Bangalore Warehouse',
            Warehouse_Code__c = 'OT-W002',
            City__c = 'Bangalore',
            State__c = 'Karnataka',
            Capacity__c = 1000,
            Active__c = true
        );

        insert new List<Warehouse__c>{hyd, blr};

        insert new List<Inventory__c>{
            buildInventory(laptop.Id, hyd.Id, 100, 10),
            buildInventory(mobile.Id, hyd.Id, 500, 0),
            buildInventory(laptop.Id, blr.Id, 50, 0),
            buildInventory(mobile.Id, blr.Id, 100, 0),
            buildInventory(headphones.Id, blr.Id, 30, 0)
        };
    }

    public static Inventory__c buildInventory(
        Id productId, Id warehouseId,
        Decimal onHand, Decimal reserved
    ) {
        return new Inventory__c(
            Product__c = productId,
            Warehouse__c = warehouseId,
            Quantity_On_Hand__c = onHand,
            Reserved_Quantity__c = reserved,
            Last_Restocked_Date__c = Date.today()
        );
    }

    public static Id getCustomerId() {
        return [
            SELECT Id FROM Account
            WHERE Name = 'Order Test Customer'
            LIMIT 1
        ].Id;
    }

    public static Product__c getProduct(String code) {
        return [
            SELECT Id, Name, Unit_Price__c
            FROM Product__c
            WHERE Product_Code__c = :code
            LIMIT 1
        ];
    }

    public static Id getWarehouseId(String code) {
        return [
            SELECT Id FROM Warehouse__c
            WHERE Warehouse_Code__c = :code
            LIMIT 1
        ].Id;
    }

    public static Order__c buildOrder(
        Id customerId, Id warehouseId
    ) {
        return new Order__c(
            Customer__c = customerId,
            Customer_Contact__c = customerId,
            Order_Date__c = Date.today(),
            Order_Status__c = 'Draft',
            Payment_Type__c = 'Cash on Delivery',
            Shipping_Address__c = 'Test Delivery Address',
            Fulfillment_Warehouse__c = warehouseId
        );
    }

    public static Order__c createDraftOrder(Id warehouseId) {

        Order__c ord = buildOrder(
            getCustomerId(), warehouseId
        );

        insert ord;
        return ord;
    }

    public static Order_Item__c buildItem(
        Id orderId, Product__c product, Decimal quantity
    ) {
        return new Order_Item__c(
            Order__c = orderId,
            Product__c = product.Id,
            Quantity__c = quantity,
            Unit_Price__c = product.Unit_Price__c
        );
    }

    public static void addItem(
        Id orderId, Product__c product, Decimal quantity
    ) {
        insert buildItem(orderId, product, quantity);
    }

    public static void changeStatus(
        Id orderId, String status
    ) {
        update new Order__c(
            Id = orderId,
            Order_Status__c = status
        );
    }

    public static void confirmOrder(Id orderId) {
        changeStatus(orderId, 'Confirmed');
    }

    public static Order__c getOrder(Id orderId) {
        return [
            SELECT Id, Name, Order_Status__c,
                   Inventory_Processing_Status__c,
                   Fulfillment_Warehouse__c,
                   Order_Total__c, Total_Paid__c,
                   Payment_Type__c, Payment_Status__c,
                   Payment_Balance__c, Shipping_Address__c
            FROM Order__c
            WHERE Id = :orderId
        ];
    }

    public static Inventory__c getInventory(
        Id productId, Id warehouseId
    ) {
        return [
            SELECT Id, Quantity_On_Hand__c,
                   Reserved_Quantity__c,
                   Available_Quantity__c, Low_Stock__c
            FROM Inventory__c
            WHERE Product__c = :productId
            AND Warehouse__c = :warehouseId
            LIMIT 1
        ];
    }

    public static void assertInventory(
        Id productId, Id warehouseId,
        Decimal onHand, Decimal reserved,
        Decimal available
    ) {
        Inventory__c inv = getInventory(
            productId, warehouseId
        );

        System.assertEquals(
            onHand, inv.Quantity_On_Hand__c
        );

        System.assertEquals(
            reserved, inv.Reserved_Quantity__c
        );

        System.assertEquals(
            available, inv.Available_Quantity__c
        );
    }

    public static void assertOrderStatus(
        Id orderId, String status, String inventoryStatus
    ) {
        Order__c ord = getOrder(orderId);

        System.assertEquals(status, ord.Order_Status__c);

        System.assertEquals(
            inventoryStatus,
            ord.Inventory_Processing_Status__c
        );
    }

    public static String getErrors(Database.Error[] errors) {

        List<String> messages = new List<String>();

        for (Database.Error err : errors) {
            messages.add(err.getMessage());
        }

        return String.join(messages, ' | ');
    }

    public static void assertBlocked(
        Database.SaveResult result, String expectedMessage
    ) {
        System.assertEquals(
            false, result.isSuccess(),
            'Operation should have been blocked.'
        );

        String errors = getErrors(result.getErrors());

        System.assert(
            errors.toLowerCase().contains(
                expectedMessage.toLowerCase()
            ),
            errors
        );
    }

    // 1. Successful reservation
    @isTest
    static void testSuccessfulReservation() {

        Product__c p = getProduct('OT-P001');
        Id wh = getWarehouseId('OT-W001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 5);

        Test.startTest();
        confirmOrder(ord.Id);
        Test.stopTest();

        assertOrderStatus(ord.Id, 'Confirmed', 'Reserved');
        assertInventory(p.Id, wh, 100, 15, 85);

        System.assertEquals(
            275000, getOrder(ord.Id).Order_Total__c
        );
    }

    // 2. Insufficient stock
    @isTest
    static void testInsufficientStock() {

        Product__c p = getProduct('OT-P001');
        Id wh = getWarehouseId('OT-W001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 91);

        Database.SaveResult result = Database.update(
            new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Confirmed'
            ), false
        );

        assertBlocked(result, 'Insufficient stock');
        assertOrderStatus(ord.Id, 'Draft', 'Not Reserved');
        assertInventory(p.Id, wh, 100, 10, 90);
    }

    // 3. Missing warehouse
    @isTest
    static void testMissingWarehouse() {

        Order__c ord = createDraftOrder(null);
        addItem(ord.Id, getProduct('OT-P001'), 2);

        Database.SaveResult result = Database.update(
            new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Confirmed'
            ), false
        );

        assertBlocked(result, 'Select a Fulfillment Warehouse');
        assertOrderStatus(ord.Id, 'Draft', 'Not Reserved');
    }

    // 4. Missing inventory
    @isTest
    static void testMissingInventory() {

        Product__c p = getProduct('OT-P003');
        Id wh = getWarehouseId('OT-W001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 2);

        Database.SaveResult result = Database.update(
            new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Confirmed'
            ), false
        );

        assertBlocked(result, 'Inventory not found');
        assertOrderStatus(ord.Id, 'Draft', 'Not Reserved');

        System.assertEquals(0, [
            SELECT COUNT() FROM Inventory__c
            WHERE Product__c = :p.Id
            AND Warehouse__c = :wh
        ]);

        assertInventory(
            p.Id, getWarehouseId('OT-W002'), 30, 0, 30
        );
    }

    // 5. Multiple products
    @isTest
    static void testMultipleProducts() {

        Id wh = getWarehouseId('OT-W002');

        Product__c p1 = getProduct('OT-P001');
        Product__c p2 = getProduct('OT-P002');
        Product__c p3 = getProduct('OT-P003');

        Order__c ord = createDraftOrder(wh);

        insert new List<Order_Item__c>{
            buildItem(ord.Id, p1, 2),
            buildItem(ord.Id, p2, 3),
            buildItem(ord.Id, p3, 4)
        };

        confirmOrder(ord.Id);

        assertOrderStatus(ord.Id, 'Confirmed', 'Reserved');

        assertInventory(p1.Id, wh, 50, 2, 48);
        assertInventory(p2.Id, wh, 100, 3, 97);
        assertInventory(p3.Id, wh, 30, 4, 26);

        System.assertEquals(
            323000, getOrder(ord.Id).Order_Total__c
        );
    }

    // 6. Repeated products
    @isTest
    static void testRepeatedProducts() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c first = createDraftOrder(wh);
        Order__c second = createDraftOrder(wh);

        insert new List<Order_Item__c>{
            buildItem(first.Id, p, 2),
            buildItem(first.Id, p, 3),
            buildItem(first.Id, p, 4),
            buildItem(second.Id, p, 40),
            buildItem(second.Id, p, 50)
        };

        confirmOrder(first.Id);

        Database.SaveResult result = Database.update(
            new Order__c(
                Id = second.Id,
                Order_Status__c = 'Confirmed'
            ), false
        );

        assertBlocked(result, 'Insufficient stock');

        assertOrderStatus(first.Id, 'Confirmed', 'Reserved');
        assertOrderStatus(second.Id, 'Draft', 'Not Reserved');

        assertInventory(p.Id, wh, 100, 19, 81);
    }

    // 7. Exact available stock
    @isTest
    static void testExactAvailableStock() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 90);

        confirmOrder(ord.Id);

        assertInventory(p.Id, wh, 100, 100, 0);

        System.assertEquals(
            true, getInventory(p.Id, wh).Low_Stock__c
        );
    }

    // 8. Zero available stock
    @isTest
    static void testZeroAvailableStock() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c first = createDraftOrder(wh);
        addItem(first.Id, p, 90);
        confirmOrder(first.Id);

        Order__c second = createDraftOrder(wh);
        addItem(second.Id, p, 1);

        Database.SaveResult result = Database.update(
            new Order__c(
                Id = second.Id,
                Order_Status__c = 'Confirmed'
            ), false
        );

        assertBlocked(result, 'Insufficient stock');
        assertInventory(p.Id, wh, 100, 100, 0);
    }

    // 9. Duplicate reservation prevention
    @isTest
    static void testDuplicateReservation() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 5);
        confirmOrder(ord.Id);

        for (Integer i = 1; i <= 3; i++) {
            update new Order__c(
                Id = ord.Id,
                Shipping_Address__c = 'Updated Address ' + i
            );
        }

        assertOrderStatus(ord.Id, 'Confirmed', 'Reserved');
        assertInventory(p.Id, wh, 100, 15, 85);

        System.assertEquals(
            'Updated Address 3',
            getOrder(ord.Id).Shipping_Address__c
        );
    }

    // 10. Warehouse change protection
    @isTest
    static void testWarehouseChangeBlocked() {

        Id hyd = getWarehouseId('OT-W001');
        Id blr = getWarehouseId('OT-W002');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(hyd);
        addItem(ord.Id, p, 5);
        confirmOrder(ord.Id);

        for (Id wh : new List<Id>{blr, null}) {

            Database.SaveResult result = Database.update(
                new Order__c(
                    Id = ord.Id,
                    Fulfillment_Warehouse__c = wh
                ), false
            );

            assertBlocked(
                result, 'Fulfillment Warehouse cannot be changed'
            );
        }

        System.assertEquals(
            hyd, getOrder(ord.Id).Fulfillment_Warehouse__c
        );

        assertInventory(p.Id, hyd, 100, 15, 85);
        assertInventory(p.Id, blr, 50, 0, 50);
    }

    // 11. Draft warehouse change
    @isTest
    static void testDraftWarehouseChange() {

        Id hyd = getWarehouseId('OT-W001');
        Id blr = getWarehouseId('OT-W002');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(hyd);
        addItem(ord.Id, p, 5);

        update new Order__c(
            Id = ord.Id,
            Fulfillment_Warehouse__c = blr
        );

        assertOrderStatus(ord.Id, 'Draft', 'Not Reserved');

        System.assertEquals(
            blr, getOrder(ord.Id).Fulfillment_Warehouse__c
        );

        assertInventory(p.Id, hyd, 100, 10, 90);
        assertInventory(p.Id, blr, 50, 0, 50);
    }

    // 12. Confirmed Order deletion protection
    @isTest
    static void testConfirmedOrderDeletion() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 5);
        confirmOrder(ord.Id);

        Database.DeleteResult result =
            Database.delete(ord, false);

        System.assertEquals(false, result.isSuccess());

        System.assert(
            getErrors(result.getErrors()).toLowerCase()
            .contains('inventory history cannot be deleted')
        );

        System.assertEquals(1, [
            SELECT COUNT() FROM Order_Item__c
            WHERE Order__c = :ord.Id
        ]);

        assertInventory(p.Id, wh, 100, 15, 85);
    }

    // 13. Draft Order deletion
    @isTest
    static void testDraftOrderDeletion() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c first = createDraftOrder(wh);
        Order__c second = createDraftOrder(wh);

        addItem(second.Id, p, 5);

        Set<Id> ids = new Set<Id>{first.Id, second.Id};

        delete new List<Order__c>{first, second};

        System.assertEquals(0, [
            SELECT COUNT() FROM Order__c
            WHERE Id IN :ids
        ]);

        System.assertEquals(0, [
            SELECT COUNT() FROM Order_Item__c
            WHERE Order__c IN :ids
        ]);

        assertInventory(p.Id, wh, 100, 10, 90);
    }

    // 14. Atomic reservation
    @isTest
    static void testAtomicReservation() {

        Id wh = getWarehouseId('OT-W002');

        Product__c p1 = getProduct('OT-P001');
        Product__c p2 = getProduct('OT-P002');
        Product__c p3 = getProduct('OT-P003');

        Order__c ord = createDraftOrder(wh);

        insert new List<Order_Item__c>{
            buildItem(ord.Id, p2, 3),
            buildItem(ord.Id, p3, 5),
            buildItem(ord.Id, p1, 51)
        };

        Database.SaveResult result = Database.update(
            new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Confirmed'
            ), false
        );

        assertBlocked(result, 'Insufficient stock');

        assertOrderStatus(ord.Id, 'Draft', 'Not Reserved');

        assertInventory(p1.Id, wh, 50, 0, 50);
        assertInventory(p2.Id, wh, 100, 0, 100);
        assertInventory(p3.Id, wh, 30, 0, 30);

        System.assertEquals(3, [
            SELECT COUNT() FROM Order_Item__c
            WHERE Order__c = :ord.Id
        ]);
    }

    // 15. Low stock integration
    @isTest
    static void testLowStockIntegration() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        System.assertEquals(
            false, getInventory(p.Id, wh).Low_Stock__c
        );

        Order__c first = createDraftOrder(wh);
        addItem(first.Id, p, 85);
        confirmOrder(first.Id);

        assertInventory(p.Id, wh, 100, 95, 5);

        System.assertEquals(
            true, getInventory(p.Id, wh).Low_Stock__c
        );

        Order__c second = createDraftOrder(wh);
        addItem(second.Id, p, 1);
        confirmOrder(second.Id);

        assertInventory(p.Id, wh, 100, 96, 4);

        System.assertEquals(
            true, getInventory(p.Id, wh).Low_Stock__c
        );
    }

    // 16. Manual Inventory status protection
    @isTest
    static void testManualStatusChange() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 5);
        confirmOrder(ord.Id);

        for (String status : new List<String>{
            'Not Reserved', 'Deducted', 'Released'
        }) {
            Database.SaveResult result = Database.update(
                new Order__c(
                    Id = ord.Id,
                    Inventory_Processing_Status__c = status
                ), false
            );

            assertBlocked(
                result,
                'Inventory Processing Status is managed automatically'
            );
        }

        Order__c draft = createDraftOrder(wh);

        assertBlocked(
            Database.update(
                new Order__c(
                    Id = draft.Id,
                    Inventory_Processing_Status__c = 'Reserved'
                ), false
            ),
            'Inventory Processing Status is managed automatically'
        );

        assertOrderStatus(ord.Id, 'Confirmed', 'Reserved');
        assertOrderStatus(draft.Id, 'Draft', 'Not Reserved');

        assertInventory(p.Id, wh, 100, 15, 85);
    }

    // 17. UPDATED: Confirmed Order cancellation
    @isTest
    static void testConfirmedOrderCancellation() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 5);
        confirmOrder(ord.Id);

        assertInventory(p.Id, wh, 100, 15, 85);

        Test.startTest();
        changeStatus(ord.Id, 'Cancelled');
        Test.stopTest();

        assertOrderStatus(ord.Id, 'Cancelled', 'Released');
        assertInventory(p.Id, wh, 100, 10, 90);
    }

    // 18. UPDATED: Premature shipping
    @isTest
    static void testPrematureShipping() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 5);
        confirmOrder(ord.Id);

        for (String status : new List<String>{
            'Shipped', 'Delivered'
        }) {
            assertBlocked(
                Database.update(
                    new Order__c(
                        Id = ord.Id,
                        Order_Status__c = status
                    ), false
                ),
                'Invalid status transition'
            );
        }

        assertOrderStatus(ord.Id, 'Confirmed', 'Reserved');
        assertInventory(p.Id, wh, 100, 15, 85);
    }

    // 19. Draft cancellation
    @isTest
    static void testDraftCancellation() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c ord = createDraftOrder(wh);
        addItem(ord.Id, p, 5);

        changeStatus(ord.Id, 'Cancelled');

        assertOrderStatus(ord.Id, 'Cancelled', 'Not Reserved');
        assertInventory(p.Id, wh, 100, 10, 90);
    }

    // 20. Invalid Order transitions
    @isTest
    static void testInvalidStatusTransition() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c draft = createDraftOrder(wh);
        addItem(draft.Id, p, 1);

        for (String status : new List<String>{
            'Processing', 'Shipped', 'Delivered'
        }) {
            assertBlocked(
                Database.update(
                    new Order__c(
                        Id = draft.Id,
                        Order_Status__c = status
                    ), false
                ),
                'Confirm the Draft Order before processing it'
            );
        }

        Order__c confirmed = createDraftOrder(wh);
        addItem(confirmed.Id, p, 5);
        confirmOrder(confirmed.Id);

        assertBlocked(
            Database.update(
                new Order__c(
                    Id = confirmed.Id,
                    Order_Status__c = 'Draft'
                ), false
            ),
            'An existing non-Draft Order cannot return to Draft'
        );

        Order__c invalidOrder = buildOrder(
            getCustomerId(), wh
        );

        invalidOrder.Order_Status__c = 'Processing';

        assertBlocked(
            Database.insert(invalidOrder, false),
            'New Orders must be created in Draft status'
        );

        invalidOrder.Order_Status__c = 'Draft';
        invalidOrder.Inventory_Processing_Status__c = 'Reserved';

        assertBlocked(
            Database.insert(invalidOrder, false),
            'New Orders cannot have an existing inventory reservation'
        );

        assertOrderStatus(draft.Id, 'Draft', 'Not Reserved');
        assertOrderStatus(confirmed.Id, 'Confirmed', 'Reserved');

        assertInventory(p.Id, wh, 100, 15, 85);
    }

    // 21. Bulk confirmation: 200 Orders
    @isTest
    static void testBulkOrderConfirmation() {

        Id wh = getWarehouseId('OT-W001');
        Id customer = getCustomerId();

        Product__c p = getProduct('OT-P002');

        List<Order__c> orders = new List<Order__c>();

        for (Integer i = 0; i < 200; i++) {
            orders.add(buildOrder(customer, wh));
        }

        insert orders;

        List<Order_Item__c> items =
            new List<Order_Item__c>();

        List<Order__c> updates = new List<Order__c>();
        Set<Id> ids = new Set<Id>();

        for (Order__c ord : orders) {

            ids.add(ord.Id);

            items.add(buildItem(ord.Id, p, 1));

            updates.add(new Order__c(
                Id = ord.Id,
                Order_Status__c = 'Confirmed'
            ));
        }

        insert items;

        Test.startTest();
        update updates;
        Test.stopTest();

        System.assertEquals(200, [
            SELECT COUNT() FROM Order__c
            WHERE Id IN :ids
            AND Order_Status__c = 'Confirmed'
            AND Inventory_Processing_Status__c = 'Reserved'
        ]);

        assertInventory(p.Id, wh, 500, 200, 300);
    }

    // 22. Bulk shared Inventory
    @isTest
    static void testBulkSharedInventory() {

        Id hyd = getWarehouseId('OT-W001');
        Id blr = getWarehouseId('OT-W002');

        Product__c p = getProduct('OT-P001');

        Order__c first = createDraftOrder(hyd);
        Order__c second = createDraftOrder(hyd);
        Order__c third = createDraftOrder(blr);

        insert new List<Order_Item__c>{
            buildItem(first.Id, p, 20),
            buildItem(second.Id, p, 30),
            buildItem(third.Id, p, 10)
        };

        update new List<Order__c>{
            new Order__c(
                Id = first.Id, Order_Status__c = 'Confirmed'
            ),
            new Order__c(
                Id = second.Id, Order_Status__c = 'Confirmed'
            ),
            new Order__c(
                Id = third.Id, Order_Status__c = 'Confirmed'
            )
        };

        assertOrderStatus(first.Id, 'Confirmed', 'Reserved');
        assertOrderStatus(second.Id, 'Confirmed', 'Reserved');
        assertOrderStatus(third.Id, 'Confirmed', 'Reserved');

        assertInventory(p.Id, hyd, 100, 60, 40);
        assertInventory(p.Id, blr, 50, 10, 40);
    }

    // 23. Partial success
    @isTest
    static void testPartialSuccess() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c first = createDraftOrder(wh);
        Order__c second = createDraftOrder(wh);

        addItem(first.Id, p, 60);
        addItem(second.Id, p, 40);

        Database.SaveResult[] results = Database.update(
            new List<Order__c>{
                new Order__c(
                    Id = first.Id,
                    Order_Status__c = 'Confirmed'
                ),
                new Order__c(
                    Id = second.Id,
                    Order_Status__c = 'Confirmed'
                )
            }, false
        );

        System.assertEquals(
            true, results[0].isSuccess()
        );

        assertBlocked(results[1], 'Insufficient stock');

        assertOrderStatus(first.Id, 'Confirmed', 'Reserved');
        assertOrderStatus(second.Id, 'Draft', 'Not Reserved');

        assertInventory(p.Id, wh, 100, 70, 30);
    }

    // 24. Transaction rollback
    @isTest
    static void testTransactionRollback() {

        Id wh = getWarehouseId('OT-W001');
        Product__c p = getProduct('OT-P001');

        Order__c first = createDraftOrder(wh);
        Order__c second = createDraftOrder(wh);

        addItem(first.Id, p, 85);
        addItem(second.Id, p, 91);

        Test.startTest();

        Boolean blocked = false;

        try {
            update new List<Order__c>{
                new Order__c(
                    Id = first.Id,
                    Order_Status__c = 'Confirmed'
                ),
                new Order__c(
                    Id = second.Id,
                    Order_Status__c = 'Confirmed'
                )
            };
        } catch (DmlException e) {

            blocked = true;

            System.assert(
                e.getMessage().contains('Insufficient stock')
            );
        }

        System.assertEquals(true, blocked);

        assertOrderStatus(first.Id, 'Draft', 'Not Reserved');
        assertOrderStatus(second.Id, 'Draft', 'Not Reserved');
        assertInventory(p.Id, wh, 100, 10, 90);

        Savepoint sp = Database.setSavepoint();

        confirmOrder(first.Id);

        assertInventory(p.Id, wh, 100, 95, 5);

        System.assertEquals(
            true, getInventory(p.Id, wh).Low_Stock__c
        );

        Database.rollback(sp);

        Test.stopTest();

        assertOrderStatus(first.Id, 'Draft', 'Not Reserved');
        assertOrderStatus(second.Id, 'Draft', 'Not Reserved');
        assertInventory(p.Id, wh, 100, 10, 90);

        System.assertEquals(
            false, getInventory(p.Id, wh).Low_Stock__c
        );
    }
}