public class InventoryTriggerHandler {

    public static void beforeInsert(
        List<Inventory__c> newInventories
    ) {

        InventoryService.generateUniqueKey(
            newInventories
        );
    }

    public static void beforeUpdate(
        List<Inventory__c> newInventories
    ) {

        InventoryService.generateUniqueKey(
            newInventories
        );
    }

    public static void beforeDelete(
        List<Inventory__c> oldInventories
    ) {

        InventoryService.validateInventoryDeletion(
            oldInventories
        );
    }
}