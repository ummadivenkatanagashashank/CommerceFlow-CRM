trigger OrderTrigger on Order__c (
    before insert,
    before update,
    before delete
) {

    if (Trigger.isBefore) {

        if (Trigger.isInsert) {

            OrderTriggerHandler.beforeInsert(
                Trigger.new
            );

        } else if (Trigger.isUpdate) {

            OrderTriggerHandler.beforeUpdate(
                Trigger.new,
                Trigger.oldMap
            );

        } else if (Trigger.isDelete) {

            OrderTriggerHandler.beforeDelete(
                Trigger.old
            );
        }
    }
}