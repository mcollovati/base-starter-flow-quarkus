package com.example.starter.base;

import com.vaadin.flow.component.html.Div;
import com.vaadin.flow.js.JsDefinition;
import com.vaadin.flow.js.JsExpression;
import com.vaadin.flow.js.JsInvokers;
import com.vaadin.flow.router.Route;

/**
 * A route with a {@code @JsDefinition} whose JavaScript can be sent as a
 * string. A production build for the mode off makes no bundle for it, other
 * modes do (vaadin/flow#28173): the build log says whether a production bundle
 * build is needed. The box shows "Q1:ok" in every mode. Left out of the 25.4
 * build (profile v254).
 */
@Route("js")
public class JsView extends Div {

    @JsDefinition
    public interface BoxJs extends JsInvokers {
        @JsExpression("this.textContent = 'Q1:' + 'ok'")
        void fill();
    }

    public JsView() {
        Div box = new Div("Not run");
        box.setId("q1");
        add(box);
        box.getElement().executeJs(BoxJs.class).fill();
    }
}
