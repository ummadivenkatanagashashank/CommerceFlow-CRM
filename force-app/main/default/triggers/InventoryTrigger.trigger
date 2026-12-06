trigger InventoryTrigger on Inventory__c (
    before insert,
    before update,
    before delete
) {

    if (Trigger.isBefore) {

        if (Trigger.isInsert) {

            InventoryTriggerHandler.beforeInsert(
                Trigger.new
            );

        } else if (Trigger.isUpdate) {

            InventoryTriggerHandler.beforeUpdate(
                Trigger.new
            );

        } else if (Trigger.isDelete) {

            InventoryTriggerHandler.beforeDelete(
                Trigger.old
            );
        }
    }
}