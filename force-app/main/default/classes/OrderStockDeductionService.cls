public without sharing class OrderStockDeductionService {

    private static String getInventoryKey(
        Id productId,
        Id warehouseId
    ) {
        return String.valueOf(productId)
            + '-'
            + String.valueOf(warehouseId);
    }

    public static void deductInventory(
        List<Order__c> newOrders,
        Map<Id, Order__c> oldMap
    ) {
        Set<Id> orderIds = new Set<Id>();
        Set<Id> productIds = new Set<Id>();
        Set<Id> warehouseIds = new Set<Id>();

        List<Order__c> dispatchOrders =
            new List<Order__c>();

        List<Order__c> deliveryOrders =
            new List<Order__c>();

        // 1. Identify eligible Order transitions.

        for (Order__c ord : newOrders) {

            if (ord.hasErrors()) {
                continue;
            }

            Order__c oldOrder = oldMap.get(ord.Id);

            if (ord.Order_Status__c ==
                oldOrder.Order_Status__c) {
                continue;
            }

            if (ord.Order_Status__c == 'Shipped') {

                if (oldOrder.Order_Status__c !=
                    'Processing' ||
                    oldOrder.Inventory_Processing_Status__c
                    != 'Reserved') {

                    ord.addError(
                        'Only Processing Orders with reserved '
                        + 'Inventory can be shipped.'
                    );
                    continue;
                }

                if (ord.Fulfillment_Warehouse__c == null) {
                    ord.addError(
                        'Fulfillment Warehouse is required.'
                    );
                    continue;
                }

                orderIds.add(ord.Id);
                warehouseIds.add(
                    ord.Fulfillment_Warehouse__c
                );
                dispatchOrders.add(ord);

            } else if (
                ord.Order_Status__c == 'Delivered'
            ) {

                if (oldOrder.Order_Status__c != 'Shipped' ||
                    oldOrder.Inventory_Processing_Status__c
                    != 'Deducted') {

                    ord.addError(
                        'Only Shipped Orders with deducted '
                        + 'Inventory can be delivered.'
                    );
                    continue;
                }

                orderIds.add(ord.Id);
                deliveryOrders.add(ord);
            }
        }

        if (orderIds.isEmpty()) {
            return;
        }

        // 2. Retrieve related Shipments.

        Map<Id, List<Shipment__c>> shipmentsByOrder =
            new Map<Id, List<Shipment__c>>();

        for (Shipment__c shipment : [
            SELECT Id,
                   Order__c,
                   Warehouse__c,
                   Shipment_Status__c,
                   Tracking_Number__c,
                   Shipping_Date__c
            FROM Shipment__c
            WHERE Order__c IN :orderIds
        ]) {
            if (!shipmentsByOrder.containsKey(
                shipment.Order__c
            )) {
                shipmentsByOrder.put(
                    shipment.Order__c,
                    new List<Shipment__c>()
                );
            }

            shipmentsByOrder.get(
                shipment.Order__c
            ).add(shipment);
        }

        // 3. Validate delivery without deducting again.

        for (Order__c ord : deliveryOrders) {

            List<Shipment__c> shipments =
                shipmentsByOrder.get(ord.Id);

            if (shipments == null ||
                shipments.size() != 1) {

                ord.addError(
                    'Exactly one valid Shipment is required.'
                );
                continue;
            }

            Shipment__c shipment = shipments[0];

            if (ord.Fulfillment_Warehouse__c == null ||
                shipment.Warehouse__c !=
                    ord.Fulfillment_Warehouse__c ||
                shipment.Shipment_Status__c !=
                    'Delivered') {

                ord.addError(
                    'A matching Delivered Shipment is required.'
                );
            }
        }

        // 4. Validate Shipment and payment for dispatch.

        Set<Id> validDispatchIds = new Set<Id>();

        for (Order__c ord : dispatchOrders) {

            List<Shipment__c> shipments =
                shipmentsByOrder.get(ord.Id);

            if (shipments == null ||
                shipments.size() != 1) {

                ord.addError(
                    'Exactly one valid Shipment is required.'
                );
                continue;
            }

            Shipment__c shipment = shipments[0];

            if (shipment.Warehouse__c !=
                ord.Fulfillment_Warehouse__c) {

                ord.addError(
                    'Shipment Warehouse must match the '
                    + 'Order Fulfillment Warehouse.'
                );
                continue;
            }

            if (shipment.Shipment_Status__c != 'Shipped') {

                ord.addError(
                    'A Shipped Shipment is required '
                    + 'before stock deduction.'
                );
                continue;
            }

            if (String.isBlank(
                    shipment.Tracking_Number__c
                ) ||
                shipment.Shipping_Date__c == null) {

                ord.addError(
                    'Tracking Number and Shipping Date '
                    + 'are required.'
                );
                continue;
            }

            Boolean paymentEligible =
                ord.Payment_Type__c == 'Cash on Delivery'
                ||
                (
                    ord.Payment_Type__c == 'Prepaid'
                    && ord.Order_Total__c != null
                    && ord.Order_Total__c > 0
                    && ord.Total_Paid__c != null
                    && ord.Total_Paid__c >=
                       ord.Order_Total__c
                );

            if (!paymentEligible) {

                ord.addError(
                    'Payment requirements must be satisfied '
                    + 'before shipping.'
                );
                continue;
            }

            validDispatchIds.add(ord.Id);
        }

        if (validDispatchIds.isEmpty()) {
            return;
        }

        // 5. Retrieve Order Items.

        Map<Id, List<Order_Item__c>> itemsByOrder =
            new Map<Id, List<Order_Item__c>>();

        for (Order_Item__c item : [
            SELECT Id,
                   Order__c,
                   Product__c,
                   Product__r.Name,
                   Quantity__c
            FROM Order_Item__c
            WHERE Order__c IN :validDispatchIds
        ]) {
            if (!itemsByOrder.containsKey(
                item.Order__c
            )) {
                itemsByOrder.put(
                    item.Order__c,
                    new List<Order_Item__c>()
                );
            }

            itemsByOrder.get(item.Order__c).add(item);
            productIds.add(item.Product__c);
        }

        // 6. Retrieve and lock Inventory records.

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

        // 7. Process each eligible Order.

        for (Order__c ord : dispatchOrders) {

            if (!validDispatchIds.contains(ord.Id)) {
                continue;
            }

            List<Order_Item__c> items =
                itemsByOrder.get(ord.Id);

            if (items == null || items.isEmpty()) {

                ord.addError(
                    'Order Items are required '
                    + 'for stock deduction.'
                );
                continue;
            }

            Map<String, Decimal> requiredQuantities =
                new Map<String, Decimal>();

            Map<String, String> productNames =
                new Map<String, String>();

            Boolean validOrder = true;

            // Aggregate repeated Products.

            for (Order_Item__c item : items) {

                if (item.Product__c == null ||
                    item.Quantity__c == null ||
                    item.Quantity__c <= 0) {

                    ord.addError(
                        'Invalid Order Item Product or Quantity.'
                    );

                    validOrder = false;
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

            if (!validOrder) {
                continue;
            }

            // 8. Validate all Products before deduction.

            for (String key :
                requiredQuantities.keySet()) {

                if (duplicateKeys.contains(key)) {

                    ord.addError(
                        'Duplicate Inventory found for '
                        + productNames.get(key)
                    );

                    validOrder = false;
                    break;
                }

                Inventory__c inv =
                    inventoryMap.get(key);

                if (inv == null) {

                    ord.addError(
                        'Inventory not found for '
                        + productNames.get(key)
                    );

                    validOrder = false;
                    break;
                }

                Decimal required =
                    requiredQuantities.get(key);

                Decimal onHand =
                    inv.Quantity_On_Hand__c == null
                    ? 0
                    : inv.Quantity_On_Hand__c;

                Decimal reserved =
                    inv.Reserved_Quantity__c == null
                    ? 0
                    : inv.Reserved_Quantity__c;

                if (reserved > onHand ||
                    onHand < required ||
                    reserved < required) {

                    ord.addError(
                        'Invalid or insufficient reserved '
                        + 'stock for '
                        + productNames.get(key)
                        + '. Required: ' + required
                        + ', On Hand: ' + onHand
                        + ', Reserved: ' + reserved
                    );

                    validOrder = false;
                    break;
                }
            }

            if (!validOrder) {
                continue;
            }

            // 9. Deduct physical and reserved stock.

            for (String key :
                requiredQuantities.keySet()) {

                Inventory__c inv =
                    inventoryMap.get(key);

                Decimal required =
                    requiredQuantities.get(key);

                inv.Quantity_On_Hand__c =
                    inv.Quantity_On_Hand__c - required;

                inv.Reserved_Quantity__c =
                    inv.Reserved_Quantity__c - required;

                inventoryToUpdate.put(inv.Id, inv);
            }

            // 10. Mark the Order as deducted.

            ord.Inventory_Processing_Status__c =
                'Deducted';
        }

        // 11. Perform bulk Inventory update.

        if (!inventoryToUpdate.isEmpty()) {
            update inventoryToUpdate.values();
        }
    }
}