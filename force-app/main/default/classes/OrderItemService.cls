public class OrderItemService {

    public static void validateOrderItems(
        List<Order_Item__c> items,
        Map<Id, Order_Item__c> oldMap
    ) {

        Set<Id> orderIds = new Set<Id>();

        // Step 1: Collect parent Order IDs
        for (Order_Item__c item : items) {

            if (item.Order__c != null) {
                orderIds.add(item.Order__c);
            }
        }

        // Step 2: Retrieve parent Orders
        Map<Id, Order__c> orderMap =
            new Map<Id, Order__c>();

        if (!orderIds.isEmpty()) {

            orderMap = new Map<Id, Order__c>([
                SELECT Id, Order_Status__c
                FROM Order__c
                WHERE Id IN :orderIds
                FOR UPDATE
            ]);
        }

        // Step 3: Validate each Order Item
        for (Order_Item__c item : items) {

            // Prevent changing the parent Order
            if (oldMap != null &&
                oldMap.containsKey(item.Id)) {

                Order_Item__c oldItem =
                    oldMap.get(item.Id);

                if (item.Order__c != oldItem.Order__c) {

                    item.addError(
                        'Changing the parent Order ' +
                        'of an existing Order Item ' +
                        'is not allowed.'
                    );

                    continue;
                }
            }

            // Retrieve the parent Order
            Order__c parentOrder =
                orderMap.get(item.Order__c);

            // Validate parent Order existence
            if (parentOrder == null) {

                item.addError(
                    'A valid parent Order is required.'
                );

                continue;
            }

            // Allow changes only for Draft Orders
            if (parentOrder.Order_Status__c != 'Draft') {

                item.addError(
                    'Order Items can only be added, ' +
                    'modified, deleted or restored ' +
                    'when the Order is in Draft status.'
                );
            }
        }
    }
}