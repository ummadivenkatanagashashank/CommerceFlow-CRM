public without sharing class OrderStockReleaseService {

    private static String getKey(
        Id productId, Id warehouseId
    ) {
        return String.valueOf(productId) + '-' +
               String.valueOf(warehouseId);
    }

    public static void releaseInventory(
        List<Order__c> newOrders,
        Map<Id, Order__c> oldMap
    ) {
        Set<Id> orderIds = new Set<Id>();
        Set<Id> productIds = new Set<Id>();
        Set<Id> warehouseIds = new Set<Id>();

        List<Order__c> ordersToRelease =
            new List<Order__c>();

        for (Order__c ord : newOrders) {

            if (ord.hasErrors()) {
                continue;
            }

            Order__c oldOrd = oldMap.get(ord.Id);

            if (
                ord.Order_Status__c == 'Cancelled' &&
                oldOrd.Order_Status__c != 'Cancelled' &&
                oldOrd.Inventory_Processing_Status__c
                    == 'Reserved'
            ) {
                if (
                    oldOrd.Order_Status__c != 'Confirmed' &&
                    oldOrd.Order_Status__c != 'Processing'
                ) {
                    ord.addError(
                        'Only unshipped reserved Orders ' +
                        'can be cancelled.'
                    );
                    continue;
                }

                if (ord.Fulfillment_Warehouse__c == null) {
                    ord.addError(
                        'Fulfillment Warehouse is required.'
                    );
                    continue;
                }

                ordersToRelease.add(ord);
                orderIds.add(ord.Id);
                warehouseIds.add(
                    ord.Fulfillment_Warehouse__c
                );
            }
        }

        if (orderIds.isEmpty()) {
            return;
        }

        Set<Id> dispatchedOrderIds = new Set<Id>();

        for (Shipment__c shp : [
            SELECT Order__c
            FROM Shipment__c
            WHERE Order__c IN :orderIds
            AND Shipment_Status__c IN
                ('Shipped', 'In Transit',
                 'Delivered', 'Returned')
        ]) {
            dispatchedOrderIds.add(shp.Order__c);
        }

        Map<Id, List<Order_Item__c>> itemsByOrder =
            new Map<Id, List<Order_Item__c>>();

        for (Order_Item__c item : [
            SELECT Id, Order__c, Product__c,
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
            productIds.add(item.Product__c);
        }

        Map<String, Inventory__c> inventoryMap =
            new Map<String, Inventory__c>();

        Set<String> duplicateKeys = new Set<String>();

        for (Inventory__c inv : [
            SELECT Id, Product__c, Warehouse__c,
                   Quantity_On_Hand__c,
                   Reserved_Quantity__c
            FROM Inventory__c
            WHERE Product__c IN :productIds
            AND Warehouse__c IN :warehouseIds
            FOR UPDATE
        ]) {
            String key = getKey(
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

        for (Order__c ord : ordersToRelease) {

            if (dispatchedOrderIds.contains(ord.Id)) {
                ord.addError(
                    'Dispatched Orders cannot be cancelled.'
                );
                continue;
            }

            List<Order_Item__c> items =
                itemsByOrder.get(ord.Id);

            if (items == null || items.isEmpty()) {
                ord.addError(
                    'Order Items are required for stock release.'
                );
                continue;
            }

            Map<String, Decimal> requiredQuantities =
                new Map<String, Decimal>();

            Boolean valid = true;

            for (Order_Item__c item : items) {

                if (
                    item.Product__c == null ||
                    item.Quantity__c == null ||
                    item.Quantity__c <= 0
                ) {
                    ord.addError('Invalid Order Item.');
                    valid = false;
                    break;
                }

                String key = getKey(
                    item.Product__c,
                    ord.Fulfillment_Warehouse__c
                );

                Decimal existing =
                    requiredQuantities.containsKey(key)
                    ? requiredQuantities.get(key)
                    : 0;

                requiredQuantities.put(
                    key, existing + item.Quantity__c
                );
            }

            if (!valid) {
                continue;
            }

            for (String key : requiredQuantities.keySet()) {

                if (
                    duplicateKeys.contains(key) ||
                    !inventoryMap.containsKey(key)
                ) {
                    ord.addError(
                        'Missing or duplicate Inventory.'
                    );
                    valid = false;
                    break;
                }

                Inventory__c inv = inventoryMap.get(key);

                if (
                    inv.Reserved_Quantity__c == null ||
                    inv.Quantity_On_Hand__c == null ||
                    inv.Reserved_Quantity__c >
                        inv.Quantity_On_Hand__c ||
                    inv.Reserved_Quantity__c <
                        requiredQuantities.get(key)
                ) {
                    ord.addError(
                        'Invalid or insufficient reserved ' +
                        'stock for cancellation.'
                    );
                    valid = false;
                    break;
                }
            }

            if (!valid) {
                continue;
            }

            for (String key : requiredQuantities.keySet()) {

                Inventory__c inv = inventoryMap.get(key);

                inv.Reserved_Quantity__c -=
                    requiredQuantities.get(key);

                inventoryToUpdate.put(inv.Id, inv);
            }

            ord.Inventory_Processing_Status__c = 'Released';
        }

        if (!inventoryToUpdate.isEmpty()) {
            update inventoryToUpdate.values();
        }
    }
}