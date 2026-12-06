public without sharing class OrderTriggerHandler {

    // Before Insert
    public static void beforeInsert(
        List<Order__c> newOrders
    ) {
        OrderInventoryService.validateNewOrders(
            newOrders
        );
    }

    // Before Update
    public static void beforeUpdate(
        List<Order__c> newOrders,
        Map<Id, Order__c> oldMap
    ) {

        // Validate Order status transitions
        OrderInventoryService.validateOrderUpdates(
            newOrders, oldMap
        );

        // Reserve stock during Order confirmation
        OrderInventoryService.reserveInventory(
            newOrders, oldMap
        );

        // Deduct stock during Shipment dispatch
        OrderStockDeductionService.deductInventory(
            newOrders, oldMap
        );

        // Release reserved stock during cancellation
        OrderStockReleaseService.releaseInventory(
            newOrders, oldMap
        );
    }

    // Before Delete
    public static void beforeDelete(
        List<Order__c> oldOrders
    ) {
        OrderInventoryService.validateOrderDeletion(
            oldOrders
        );
    }
}