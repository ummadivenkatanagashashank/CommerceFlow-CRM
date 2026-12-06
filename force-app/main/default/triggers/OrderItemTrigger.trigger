trigger OrderItemTrigger on Order_Item__c
    (before insert, before update,
     before delete, after undelete) {

    if (Trigger.isBefore) {

        if (Trigger.isInsert) {

            OrderItemTriggerHandler.beforeInsert(
                Trigger.new
            );

        } else if (Trigger.isUpdate) {

            OrderItemTriggerHandler.beforeUpdate(
                Trigger.new,
                Trigger.oldMap
            );

        } else if (Trigger.isDelete) {

            OrderItemTriggerHandler.beforeDelete(
                Trigger.old
            );
        }

    } else if (Trigger.isAfter &&
               Trigger.isUndelete) {

        OrderItemTriggerHandler.afterUndelete(
            Trigger.new
        );
    }
}