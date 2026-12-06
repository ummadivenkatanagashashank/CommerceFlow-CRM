public class InventoryService {

    // Generate unique Product + Warehouse key
    public static void generateUniqueKey(
        List<Inventory__c> inventories
    ) {

        for (Inventory__c inv : inventories) {

            if (inv.Product__c == null ||
                inv.Warehouse__c == null) {

                inv.addError(
                    'Product and Warehouse are required.'
                );

                continue;
            }

            inv.Inventory_Unique_Key__c =
                String.valueOf(inv.Product__c) + '-' +
                String.valueOf(inv.Warehouse__c);
        }
    }

    // Prevent deletion of reserved Inventory
    public static void validateInventoryDeletion(
        List<Inventory__c> inventories
    ) {

        for (Inventory__c inv : inventories) {

            if (inv.Reserved_Quantity__c != null &&
                inv.Reserved_Quantity__c > 0) {

                inv.addError(
                    'Inventory cannot be deleted while reserved stock exists.'
                );
            }
        }
    }
}