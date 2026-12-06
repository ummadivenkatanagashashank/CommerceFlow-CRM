public without sharing class OrderInventoryService {

    // Generate Inventory Key
    private static String getInventoryKey(
        Id productId, Id warehouseId
    ) {
        return String.valueOf(productId) + '-' +
               String.valueOf(warehouseId);
    }

    // Validate New Orders
    public static void validateNewOrders(
        List<Order__c> newOrders
    ) {
        for (Order__c ord : newOrders) {

            if (ord.Order_Status__c != 'Draft') {
                ord.addError(
                    'New Orders must be created in Draft status.'
                );
                continue;
            }

            if (
                ord.Inventory_Processing_Status__c != null &&
                ord.Inventory_Processing_Status__c != 'Not Reserved'
            ) {
                ord.addError(
                    'New Orders cannot have an existing inventory reservation.'
                );
                continue;
            }

            ord.Inventory_Processing_Status__c = 'Not Reserved';
        }
    }

    // Validate Order Updates
    public static void validateOrderUpdates(
        List<Order__c> newOrders,
        Map<Id, Order__c> oldMap
    ) {
        for (Order__c ord : newOrders) {

            Order__c oldOrd = oldMap.get(ord.Id);

            // Prevent manual Inventory Status changes
            if (
                ord.Inventory_Processing_Status__c !=
                oldOrd.Inventory_Processing_Status__c
            ) {
                ord.addError(
                    'Inventory Processing Status is managed automatically.'
                );
                continue;
            }

            // Prevent Warehouse changes after confirmation
            if (
                oldOrd.Order_Status__c != 'Draft' &&
                ord.Fulfillment_Warehouse__c !=
                oldOrd.Fulfillment_Warehouse__c
            ) {
                ord.addError(
                    'Fulfillment Warehouse cannot be changed after confirmation.'
                );
                continue;
            }

            // Prevent returning to Draft
            if (
                oldOrd.Order_Status__c != 'Draft' &&
                ord.Order_Status__c == 'Draft'
            ) {
                ord.addError(
                    'An existing non-Draft Order cannot return to Draft.'
                );
                continue;
            }

            // Validate Draft Order transitions
            if (
                oldOrd.Order_Status__c == 'Draft' &&
                ord.Order_Status__c != 'Draft' &&
                ord.Order_Status__c != 'Confirmed' &&
                ord.Order_Status__c != 'Cancelled'
            ) {
                ord.addError(
                    'Confirm the Draft Order before processing it.'
                );
                continue;
            }

            // No status change
            if (
                ord.Order_Status__c ==
                oldOrd.Order_Status__c
            ) {
                continue;
            }

            // Validate Reserved Orders
            if (
                oldOrd.Inventory_Processing_Status__c ==
                'Reserved'
            ) {
                Boolean validTransition =

                    (
                        oldOrd.Order_Status__c == 'Confirmed' &&
                        ord.Order_Status__c == 'Processing'
                    )

                    ||

                    (
                        oldOrd.Order_Status__c == 'Confirmed' &&
                        ord.Order_Status__c == 'Cancelled'
                    )

                    ||

                    (
                        oldOrd.Order_Status__c == 'Processing' &&
                        ord.Order_Status__c == 'Shipped'
                    )

                    ||

                    (
                        oldOrd.Order_Status__c == 'Processing' &&
                        ord.Order_Status__c == 'Cancelled'
                    );

                if (!validTransition) {
                    ord.addError(
                        'Invalid status transition for an Order with reserved Inventory.'
                    );
                    continue;
                }
            }

            // Validate Deducted Orders
            if (
                oldOrd.Inventory_Processing_Status__c ==
                'Deducted'
            ) {
                Boolean validTransition =
                    oldOrd.Order_Status__c == 'Shipped' &&
                    ord.Order_Status__c == 'Delivered';

                if (!validTransition) {
                    ord.addError(
                        'Invalid status transition after Inventory deduction.'
                    );
                    continue;
                }
            }

            // Prevent reopening Released Orders
            if (
                oldOrd.Inventory_Processing_Status__c ==
                'Released'
            ) {
                ord.addError(
                    'Orders with released Inventory cannot be reopened.'
                );
                continue;
            }

            // Prevent reopening Cancelled Orders
            if (oldOrd.Order_Status__c == 'Cancelled') {
                ord.addError(
                    'Cancelled Orders cannot be reopened.'
                );
                continue;
            }
        }
    }

    // Reserve Inventory
    public static void reserveInventory(
        List<Order__c> newOrders,
        Map<Id, Order__c> oldMap
    ) {
        Set<Id> orderIds = new Set<Id>();
        Set<Id> productIds = new Set<Id>();
        Set<Id> warehouseIds = new Set<Id>();

        List<Order__c> ordersToReserve =
            new List<Order__c>();

        // Identify Orders requiring reservation
        for (Order__c ord : newOrders) {

            if (ord.hasErrors()) {
                continue;
            }

            Order__c oldOrd = oldMap.get(ord.Id);

            if (
                oldOrd.Order_Status__c == 'Draft' &&
                ord.Order_Status__c == 'Confirmed'
            ) {

                if (
                    ord.Inventory_Processing_Status__c != null &&
                    ord.Inventory_Processing_Status__c !=
                    'Not Reserved'
                ) {
                    ord.addError(
                        'This Order is not eligible for a new reservation.'
                    );
                    continue;
                }

                if (ord.Fulfillment_Warehouse__c == null) {
                    ord.addError(
                        'Select a Fulfillment Warehouse before confirming the Order.'
                    );
                    continue;
                }

                ordersToReserve.add(ord);
                orderIds.add(ord.Id);

                warehouseIds.add(
                    ord.Fulfillment_Warehouse__c
                );
            }
        }

        if (orderIds.isEmpty()) {
            return;
        }

        // Retrieve Order Items
        Map<Id, List<Order_Item__c>> itemsByOrder =
            new Map<Id, List<Order_Item__c>>();

        for (Order_Item__c item : [
            SELECT Id,
                   Order__c,
                   Product__c,
                   Product__r.Name,
                   Quantity__c
            FROM Order_Item__c
            WHERE Order__c IN :orderIds
        ]) {

            if (!itemsByOrder.containsKey(item.Order__c)) {
                itemsByOrder.put(
                    item.Order__c,
                    new List<Order_Item__c>()
                );
            }

            itemsByOrder.get(item.Order__c).add(item);

            if (item.Product__c != null) {
                productIds.add(item.Product__c);
            }
        }

        // Retrieve and lock Inventory records
        Map<String, Inventory__c> inventoryMap =
            new Map<String, Inventory__c>();

        Set<String> duplicateKeys = new Set<String>();

        for (Inventory__c inv : [
            SELECT Id,
                   Product__c,
                   Warehouse__c,
                   Quantity_On_Hand__c,
                   Reserved_Quantity__c
            FROM Inventory__c
            WHERE Product__c IN :productIds
            AND Warehouse__c IN :warehouseIds
            FOR UPDATE
        ]) {

            String key = getInventoryKey(
                inv.Product__c,
                inv.Warehouse__c
            );

            if (inventoryMap.containsKey(key)) {
                duplicateKeys.add(key);
            }

            inventoryMap.put(key, inv);
        }

        Map<Id, Inventory__c> inventoryToUpdate =
            new Map<Id, Inventory__c>();

        // Process each Order
        for (Order__c ord : ordersToReserve) {

            List<Order_Item__c> items =
                itemsByOrder.get(ord.Id);

            if (items == null || items.isEmpty()) {
                ord.addError(
                    'Add at least one Order Item before confirmation.'
                );
                continue;
            }

            Map<String, Decimal> requiredQuantities =
                new Map<String, Decimal>();

            Map<String, String> productNames =
                new Map<String, String>();

            Boolean valid = true;

            // Aggregate repeated Products
            for (Order_Item__c item : items) {

                if (
                    item.Product__c == null ||
                    item.Quantity__c == null ||
                    item.Quantity__c <= 0
                ) {
                    ord.addError(
                        'Order Items must have a valid Product and Quantity.'
                    );
                    valid = false;
                    break;
                }

                String key = getInventoryKey(
                    item.Product__c,
                    ord.Fulfillment_Warehouse__c
                );

                Decimal existingQuantity =
                    requiredQuantities.containsKey(key)
                    ? requiredQuantities.get(key)
                    : 0;

                requiredQuantities.put(
                    key,
                    existingQuantity + item.Quantity__c
                );

                productNames.put(
                    key,
                    item.Product__r.Name
                );
            }

            if (!valid) {
                continue;
            }

            // Validate all Products before reservation
            for (String key : requiredQuantities.keySet()) {

                String productName = productNames.get(key);

                if (duplicateKeys.contains(key)) {
                    ord.addError(
                        'Duplicate Inventory records found for ' +
                        productName + '.'
                    );
                    valid = false;
                    break;
                }

                if (!inventoryMap.containsKey(key)) {
                    ord.addError(
                        'Inventory not found for ' +
                        productName +
                        ' in the selected warehouse.'
                    );
                    valid = false;
                    break;
                }

                Inventory__c inv = inventoryMap.get(key);

                Decimal onHand =
                    inv.Quantity_On_Hand__c == null
                    ? 0
                    : inv.Quantity_On_Hand__c;

                Decimal reserved =
                    inv.Reserved_Quantity__c == null
                    ? 0
                    : inv.Reserved_Quantity__c;

                Decimal available = onHand - reserved;

                Decimal required =
                    requiredQuantities.get(key);

                if (required > available) {
                    ord.addError(
                        'Insufficient stock for ' +
                        productName +
                        '. Required: ' + required +
                        ', Available: ' + available
                    );

                    valid = false;
                    break;
                }
            }

            if (!valid) {
                continue;
            }

            // Reserve Inventory
            for (String key : requiredQuantities.keySet()) {

                Inventory__c inv = inventoryMap.get(key);

                Decimal reserved =
                    inv.Reserved_Quantity__c == null
                    ? 0
                    : inv.Reserved_Quantity__c;

                inv.Reserved_Quantity__c =
                    reserved + requiredQuantities.get(key);

                inventoryToUpdate.put(inv.Id, inv);
            }

            // Update Inventory Processing Status
            ord.Inventory_Processing_Status__c = 'Reserved';
        }

        // Bulk Inventory Update
        if (!inventoryToUpdate.isEmpty()) {
            update inventoryToUpdate.values();
        }
    }

    // Prevent deletion of processed Orders
    public static void validateOrderDeletion(
        List<Order__c> oldOrders
    ) {
        for (Order__c ord : oldOrders) {

            if (
                ord.Order_Status__c != 'Draft' ||
                ord.Inventory_Processing_Status__c == 'Reserved' ||
                ord.Inventory_Processing_Status__c == 'Deducted' ||
                ord.Inventory_Processing_Status__c == 'Released'
            ) {
                ord.addError(
                    'Orders with processing or inventory history cannot be deleted.'
                );
            }
        }
    }
}