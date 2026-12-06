public class OrderItemTriggerHandler {

    public static void beforeInsert(
        List<Order_Item__c> newItems
    ) {

        OrderItemService.validateOrderItems(
            newItems,
            null
        );
    }

    public static void beforeUpdate(
        List<Order_Item__c> newItems,
        Map<Id, Order_Item__c> oldMap
    ) {

        OrderItemService.validateOrderItems(
            newItems,
            oldMap
        );
    }

    public static void beforeDelete(
        List<Order_Item__c> oldItems
    ) {

        OrderItemService.validateOrderItems(
            oldItems,
            null
        );
    }

    public static void afterUndelete(
        List<Order_Item__c> restoredItems
    ) {

        OrderItemService.validateOrderItems(
            restoredItems,
            null
        );
    }
}