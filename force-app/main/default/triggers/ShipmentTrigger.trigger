trigger ShipmentTrigger on Shipment__c (before delete) {

    for (Shipment__c shp : Trigger.old) {

        if (
            shp.Shipment_Status__c == 'Shipped' ||
            shp.Shipment_Status__c == 'In Transit' ||
            shp.Shipment_Status__c == 'Delivered' ||
            shp.Shipment_Status__c == 'Returned'
        ) {
            shp.addError(
                'Dispatched Shipments cannot be deleted.'
            );
        }
    }
}