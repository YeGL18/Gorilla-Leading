package com.gorilla.leading;

import android.content.Intent;
import android.net.Uri;

import androidx.annotation.NonNull;
import androidx.car.app.CarAppService;
import androidx.car.app.CarContext;
import androidx.car.app.Screen;
import androidx.car.app.Session;
import androidx.car.app.model.Action;
import androidx.car.app.model.CarLocation;
import androidx.car.app.model.ItemList;
import androidx.car.app.model.Metadata;
import androidx.car.app.model.Pane;
import androidx.car.app.model.PaneTemplate;
import androidx.car.app.model.Place;
import androidx.car.app.model.PlaceListMapTemplate;
import androidx.car.app.model.PlaceMarker;
import androidx.car.app.model.Row;
import androidx.car.app.model.Template;
import androidx.car.app.validation.HostValidator;

import java.util.List;
import java.util.Locale;

public final class GorillaCarService extends CarAppService {
    @NonNull @Override public HostValidator createHostValidator() {
        return new HostValidator.Builder(this)
            .addAllowedHosts(androidx.car.app.R.array.hosts_allowlist_sample).build();
    }

    @NonNull @Override public Session onCreateSession() {
        return new Session() {
            @NonNull @Override public Screen onCreateScreen(@NonNull Intent intent) {
                return new CarPlaces(getCarContext());
            }
        };
    }

    private static final class CarPlaces extends Screen {
        private final ParkingMemory memory;
        private final SwiftStrings strings;
        private List<JourneyStore.Place> destinations = List.of();
        private boolean loading = true;

        CarPlaces(CarContext context) {
            super(context);
            memory = ParkingMemory.shared(context);
            strings = new SwiftStrings(context, memory.snapshot().language());
            JourneyStore store = JourneyStore.get(context);
            store.async(store::places, places -> {
                destinations = places;
                loading = false;
                invalidate();
            }, () -> {
                loading = false;
                invalidate();
            });
        }

        @NonNull @Override public Template onGetTemplate() {
            PlaceListMapTemplate.Builder template = new PlaceListMapTemplate.Builder().setHeaderAction(Action.APP_ICON)
                .setTitle("Gorilla Leading");
            if (loading) return template.setLoading(true).build();
            ItemList.Builder rows = new ItemList.Builder().setNoItemsMessage(strings.translate(
                "未有泊車位置或已儲存目的地", "No saved parking location or destinations"));
            ParkingMemory.Entry parked = memory.active();
            if (parked != null) rows.addItem(row(strings.translate("泊車記憶", "Parking memory"),
                parked.address() + (parked.floor().isBlank() ? "" : " · " + parked.floor()), parked.point(), "P"));
            for (JourneyStore.Place place : destinations.stream().limit(5).toList()) {
                rows.addItem(row(place.name(), "", place.point(), "•"));
            }
            return template.setItemList(rows.build()).build();
        }

        private Row row(String title, String subtitle, ParkingMemory.Point point, String marker) {
            Place place = new Place.Builder(CarLocation.create(point.latitude(), point.longitude()))
                .setMarker(new PlaceMarker.Builder().setLabel(marker).build()).build();
            Row.Builder row = new Row.Builder().setTitle(title).setBrowsable(true)
                .setMetadata(new Metadata.Builder().setPlace(place).build())
                .setOnClickListener(() -> getScreenManager().push(new Screen(getCarContext()) {
                    @NonNull @Override public Template onGetTemplate() {
                        String label = strings.translate("導航", "Directions");
                        Action navigate = new Action.Builder().setTitle(label).setOnClickListener(() -> {
                            String uri = String.format(Locale.ROOT, "geo:%.6f,%.6f", point.latitude(), point.longitude());
                            getCarContext().startCarApp(new Intent(CarContext.ACTION_NAVIGATE, Uri.parse(uri)));
                        }).build();
                        Pane pane = new Pane.Builder().addRow(new Row.Builder().setTitle(title)
                            .addText(subtitle.isBlank() ? label : subtitle).build()).addAction(navigate).build();
                        return new PaneTemplate.Builder(pane).setHeaderAction(Action.BACK).setTitle("Gorilla Leading").build();
                    }
                }));
            if (!subtitle.isBlank()) row.addText(subtitle);
            return row.build();
        }
    }
}
